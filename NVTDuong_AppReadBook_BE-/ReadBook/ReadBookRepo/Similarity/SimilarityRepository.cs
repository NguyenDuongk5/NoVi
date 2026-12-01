using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Dapper;
using Microsoft.Extensions.Configuration;
using MySqlConnector;
using ReadBookRepo.Publishing;

namespace ReadBookRepo.Similarity;

public sealed partial class SimilarityRepository(IConfiguration configuration) : ISimilarityRepository
{
    private const int ShingleSize = 5;
    private const int MinimumWords = 20;
    private const decimal MinimumStoredPercent = 5m;
    private const string AlgorithmName = "word-5gram-containment-v1";
    private readonly string _connectionString = configuration.GetConnectionString("Default")
        ?? throw new InvalidOperationException("ConnectionStrings:Default is not configured.");

    public async Task<SimilarityCheckResult> RunAsync(Guid adminId, string targetType,
        Guid targetId, CancellationToken cancellationToken = default)
    {
        var normalizedType = NormalizeType(targetType);
        await using var connection = new MySqlConnection(_connectionString);
        await connection.OpenAsync(cancellationToken);
        await RequireAdminAsync(connection, adminId, cancellationToken);
        var lockName = $"novi:similarity:{normalizedType}:{targetId:N}";
        var acquired = await connection.ExecuteScalarAsync<int>(new CommandDefinition(
            "SELECT GET_LOCK(@Name,0)", new { Name = lockName }, cancellationToken: cancellationToken));
        if (acquired != 1)
            throw new PublishingException(409, "Nội dung này đang được kiểm tra tương đồng.");

        Guid? checkId = null;
        try
        {
            var subject = await LoadSubjectAsync(connection, normalizedType, targetId,
                cancellationToken) ?? throw new PublishingException(404,
                    "Nội dung không còn trong hàng chờ kiểm duyệt.");
            var totalWords = subject.Chapters.Sum(x => Tokenize(x.Content).Length);
            checkId = Guid.NewGuid();
            await connection.ExecuteAsync(new CommandDefinition("""
                INSERT INTO similarity_check(check_id,novel_id,checked_by,status,target_type,target_id,
                  content_hash,algorithm,outcome,is_current,source_word_count,created_at)
                VALUES(@CheckId,@NovelId,@AdminId,1,@TargetType,@TargetId,@Hash,@Algorithm,0,1,@WordCount,UTC_TIMESTAMP())
                """, new { CheckId = checkId, subject.NovelId, AdminId = adminId,
                    TargetType = normalizedType, TargetId = targetId, Hash = ContentHash(subject),
                    Algorithm = AlgorithmName, WordCount = totalWords },
                cancellationToken: cancellationToken));

            if (totalWords < MinimumWords || subject.Chapters.Count == 0)
            {
                await CompleteAsync(connection, checkId.Value, subject, 1, 0m, [], cancellationToken);
                return await GetByIdAsync(connection, checkId.Value, cancellationToken);
            }

            var corpus = (await connection.QueryAsync<CorpusChapter>(new CommandDefinition("""
                SELECT c.chapter_id ChapterId,c.novel_id NovelId,n.title NovelTitle,
                       c.chapter_number ChapterNumber,c.title ChapterTitle,c.content Content
                FROM chapter c JOIN novel n ON n.novel_id=c.novel_id
                WHERE c.review_status=1 AND c.visibility=0 AND c.deleted_at IS NULL
                  AND n.review_status=1 AND n.visibility=0 AND n.deleted_at IS NULL
                """, cancellationToken: cancellationToken))).AsList();

            var matches = new List<CalculatedMatch>();
            decimal weightedScore = 0;
            var totalWeight = 0;
            foreach (var source in subject.Chapters)
            {
                var sourceTokens = Tokenize(source.Content);
                if (sourceTokens.Length < MinimumWords) continue;
                var sourceShingles = Shingles(sourceTokens);
                var best = 0m;
                foreach (var candidate in corpus)
                {
                    // A revision must never match its own currently published chapter.
                    if (candidate.ChapterId == source.ChapterId) continue;
                    var candidateShingles = Shingles(Tokenize(candidate.Content));
                    if (candidateShingles.Count == 0) continue;
                    var shared = sourceShingles.Intersect(candidateShingles).ToArray();
                    var score = Math.Round(shared.Length * 100m / sourceShingles.Count, 2);
                    if (score > best) best = score;
                    if (score >= MinimumStoredPercent)
                        matches.Add(new(source, candidate, score, shared.Length,
                            shared.FirstOrDefault()));
                }
                weightedScore += best * sourceShingles.Count;
                totalWeight += sourceShingles.Count;
            }

            var overall = totalWeight == 0 ? 0m : Math.Round(weightedScore / totalWeight, 2);
            var topMatches = matches.OrderByDescending(x => x.Percent)
                .ThenBy(x => x.Candidate.ChapterId).Take(20).ToList();
            await CompleteAsync(connection, checkId.Value, subject,
                topMatches.Count == 0 ? (byte)2 : (byte)3, overall, topMatches,
                cancellationToken);
            return await GetByIdAsync(connection, checkId.Value, cancellationToken);
        }
        catch (PublishingException) { throw; }
        catch
        {
            if (checkId is not null)
                await connection.ExecuteAsync(new CommandDefinition("""
                    UPDATE similarity_check SET status=3,outcome=4,
                      error_message='Không thể hoàn tất kiểm tra tương đồng.',completed_at=UTC_TIMESTAMP()
                    WHERE check_id=@CheckId
                    """, new { CheckId = checkId }, cancellationToken: cancellationToken));
            throw new PublishingException(500,
                "Kiểm tra tương đồng thất bại. Vui lòng thử lại.");
        }
        finally
        {
            await connection.ExecuteScalarAsync<int>(new CommandDefinition(
                "SELECT RELEASE_LOCK(@Name)", new { Name = lockName },
                cancellationToken: CancellationToken.None));
        }
    }

    public async Task<SimilarityCheckResult> GetLatestAsync(string targetType, Guid targetId,
        CancellationToken cancellationToken = default)
    {
        var normalizedType = NormalizeType(targetType);
        await using var connection = new MySqlConnection(_connectionString);
        await connection.OpenAsync(cancellationToken);
        var checkId = await connection.ExecuteScalarAsync<Guid?>(new CommandDefinition("""
            SELECT check_id FROM similarity_check
            WHERE target_type=@TargetType AND target_id=@TargetId
            ORDER BY created_at DESC,check_id DESC LIMIT 1
            """, new { TargetType = normalizedType, TargetId = targetId },
            cancellationToken: cancellationToken));
        return checkId is null ? NotChecked(normalizedType, targetId)
            : await GetByIdAsync(connection, checkId.Value, cancellationToken);
    }

    private static async Task CompleteAsync(MySqlConnection connection, Guid checkId,
        Subject subject, byte outcome, decimal overall,
        IReadOnlyList<CalculatedMatch> matches, CancellationToken cancellationToken)
    {
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await connection.ExecuteAsync(new CommandDefinition("""
            UPDATE similarity_check SET is_current=0
            WHERE novel_id=@NovelId AND check_id<>@CheckId AND is_current=1
              AND ((@SubjectChapterId IS NULL AND subject_chapter_id IS NULL)
                OR subject_chapter_id=@SubjectChapterId)
            """, new { subject.NovelId, CheckId = checkId, subject.SubjectChapterId },
            transaction, cancellationToken: cancellationToken));
        await connection.ExecuteAsync(new CommandDefinition("""
            UPDATE similarity_check SET status=2,outcome=@Outcome,overall_percent=@Overall,
              subject_chapter_id=@SubjectChapterId,completed_at=UTC_TIMESTAMP()
            WHERE check_id=@CheckId
            """, new { Outcome = outcome, Overall = overall, subject.SubjectChapterId,
                CheckId = checkId }, transaction, cancellationToken: cancellationToken));
        foreach (var match in matches)
            await connection.ExecuteAsync(new CommandDefinition("""
                INSERT INTO similarity_match(check_id,chapter_id,matched_chapter_id,
                  similarity_percent,shared_shingles,source_excerpt,matched_excerpt)
                VALUES(@CheckId,@SourceChapterId,@MatchedChapterId,@Percent,@Shared,@Excerpt,@Excerpt)
                """, new { CheckId = checkId, SourceChapterId = match.Source.ChapterId,
                    MatchedChapterId = match.Candidate.ChapterId, match.Percent,
                    Shared = match.Shared, match.Excerpt }, transaction,
                cancellationToken: cancellationToken));
        await transaction.CommitAsync(cancellationToken);
    }

    private static async Task<SimilarityCheckResult> GetByIdAsync(MySqlConnection connection,
        Guid checkId, CancellationToken cancellationToken)
    {
        var row = await connection.QuerySingleAsync<CheckRow>(new CommandDefinition("""
            SELECT check_id CheckId,target_type TargetType,target_id TargetId,status Status,
              outcome Outcome,is_current IsCurrent,algorithm Algorithm,overall_percent OverallPercent,
              source_word_count SourceWordCount,created_at CreatedAt,completed_at CompletedAt,
              error_message ErrorMessage
            FROM similarity_check WHERE check_id=@CheckId
            """, new { CheckId = checkId }, cancellationToken: cancellationToken));
        var matchRows = (await connection.QueryAsync<MatchRow>(new CommandDefinition("""
            SELECT sm.match_id MatchId,sm.chapter_id SourceChapterId,
              sc.title SourceChapterTitle,mn.novel_id MatchedNovelId,mn.title MatchedNovelTitle,
              mc.chapter_id MatchedChapterId,mc.chapter_number MatchedChapterNumber,
              mc.title MatchedChapterTitle,sm.similarity_percent SimilarityPercent,
              sm.shared_shingles SharedShingles,sm.source_excerpt SourceExcerpt,
              sm.matched_excerpt MatchedExcerpt
            FROM similarity_match sm JOIN chapter sc ON sc.chapter_id=sm.chapter_id
            JOIN chapter mc ON mc.chapter_id=sm.matched_chapter_id
            JOIN novel mn ON mn.novel_id=mc.novel_id
            WHERE sm.check_id=@CheckId
            ORDER BY sm.similarity_percent DESC,sm.match_id
            """, new { CheckId = checkId }, cancellationToken: cancellationToken))).AsList();
        var matches = matchRows.Select(match => new SimilarityMatchResult(
            match.MatchId, match.SourceChapterId, match.SourceChapterTitle,
            match.MatchedNovelId, match.MatchedNovelTitle, match.MatchedChapterId,
            checked((uint)match.MatchedChapterNumber), match.MatchedChapterTitle,
            match.SimilarityPercent, checked((int)match.SharedShingles),
            match.SourceExcerpt, match.MatchedExcerpt)).ToList();
        var (state, label) = State(row.Status, row.Outcome);
        return new(row.CheckId, row.TargetType, row.TargetId, state, label,
            row.IsCurrent != 0, row.Algorithm, row.OverallPercent,
            row.SourceWordCount, row.CreatedAt, row.CompletedAt, row.ErrorMessage, matches);
    }

    private static async Task<Subject?> LoadSubjectAsync(MySqlConnection connection,
        string type, Guid id, CancellationToken cancellationToken)
    {
        if (type is "chapter" or "chapterRevision")
        {
            var sql = type == "chapter" ? """
                SELECT c.novel_id NovelId,c.chapter_id ChapterId,c.title Title,c.content Content
                FROM chapter c WHERE c.chapter_id=@Id AND c.review_status=0 AND c.deleted_at IS NULL
                """ : """
                SELECT c.novel_id NovelId,c.chapter_id ChapterId,cr.title Title,cr.content Content
                FROM chapter_revision cr JOIN chapter c ON c.chapter_id=cr.chapter_id
                WHERE cr.revision_id=@Id AND cr.review_status=0 AND c.deleted_at IS NULL
                """;
            var row = await connection.QuerySingleOrDefaultAsync<SubjectRow>(
                new CommandDefinition(sql, new { Id = id }, cancellationToken: cancellationToken));
            return row is null ? null : new(row.NovelId, row.ChapterId,
                [new(row.ChapterId, row.Title, row.Content)]);
        }

        var novelId = type == "novel"
            ? await connection.ExecuteScalarAsync<Guid?>(new CommandDefinition(
                "SELECT novel_id FROM novel WHERE novel_id=@Id AND review_status=0 AND deleted_at IS NULL",
                new { Id = id }, cancellationToken: cancellationToken))
            : await connection.ExecuteScalarAsync<Guid?>(new CommandDefinition(
                "SELECT novel_id FROM novel_revision WHERE revision_id=@Id AND review_status=0",
                new { Id = id }, cancellationToken: cancellationToken));
        if (novelId is null) return null;
        var chapters = (await connection.QueryAsync<SubjectChapter>(new CommandDefinition("""
            SELECT c.chapter_id ChapterId,c.title Title,
              COALESCE((SELECT cr.content FROM chapter_revision cr
                WHERE cr.chapter_id=c.chapter_id AND cr.review_status=0
                ORDER BY cr.submitted_at DESC LIMIT 1),c.content) Content
            FROM chapter c WHERE c.novel_id=@NovelId AND c.deleted_at IS NULL
            ORDER BY c.chapter_number,c.chapter_id
            """, new { NovelId = novelId }, cancellationToken: cancellationToken))).AsList();
        return new(novelId.Value, null, chapters);
    }

    private static string ContentHash(Subject subject)
    {
        var value = string.Join("\n", subject.Chapters.OrderBy(x => x.ChapterId)
            .Select(x => $"{x.ChapterId:N}:{Normalize(x.Content)}"));
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value))).ToLowerInvariant();
    }
    private static string[] Tokenize(string text) => Normalize(text).Split(' ',
        StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
    private static string Normalize(string text) =>
        NonWordRegex().Replace(text.ToLowerInvariant(), " ").Trim();
    private static HashSet<string> Shingles(string[] words)
    {
        var result = new HashSet<string>(StringComparer.Ordinal);
        for (var index = 0; index <= words.Length - ShingleSize; index++)
            result.Add(string.Join(' ', words, index, ShingleSize));
        return result;
    }
    private static string NormalizeType(string type) => type.ToLowerInvariant() switch
    {
        "novel" => "novel", "chapter" => "chapter",
        "novelrevision" or "novel-revision" => "novelRevision",
        "chapterrevision" or "chapter-revision" => "chapterRevision",
        _ => throw new PublishingException(400, "Loại nội dung kiểm duyệt không hợp lệ.")
    };
    private static async Task RequireAdminAsync(MySqlConnection connection, Guid id,
        CancellationToken cancellationToken)
    {
        var state = await connection.QuerySingleOrDefaultAsync<UserState>(new CommandDefinition(
            "SELECT role Role,status Status FROM user WHERE user_id=@Id", new { Id = id },
            cancellationToken: cancellationToken));
        if (state is null || state.Status != 1 || state.Role != 2)
            throw new PublishingException(403, "Bạn không có quyền kiểm tra tương đồng.");
    }
    private static SimilarityCheckResult NotChecked(string type, Guid id) =>
        new(null, type, id, "notChecked", "Chưa kiểm tra", true, AlgorithmName,
            null, 0, null, null, null, []);
    private static (string, string) State(byte status, byte outcome) => (status, outcome) switch
    {
        (3, _) or (_, 4) => ("failed", "Kiểm tra thất bại"),
        (1, _) => ("processing", "Đang kiểm tra"),
        (2, 1) => ("insufficient", "Không đủ văn bản"),
        (2, 2) => ("noMatch", "Không tìm thấy nội dung tương đồng"),
        (2, 3) => ("matches", "Đã tìm thấy nội dung tương đồng"),
        _ => ("pending", "Chưa kiểm tra")
    };

    [GeneratedRegex("[^\\p{L}\\p{N}]+", RegexOptions.Compiled)]
    private static partial Regex NonWordRegex();
    private sealed record Subject(Guid NovelId, Guid? SubjectChapterId,
        IReadOnlyList<SubjectChapter> Chapters);
    private sealed record SubjectChapter(Guid ChapterId, string Title, string Content);
    private sealed class SubjectRow { public Guid NovelId { get; init; } public Guid ChapterId { get; init; } public string Title { get; init; } = ""; public string Content { get; init; } = ""; }
    private sealed class CorpusChapter { public Guid ChapterId { get; init; } public Guid NovelId { get; init; } public string NovelTitle { get; init; } = ""; public ulong ChapterNumber { get; init; } public string ChapterTitle { get; init; } = ""; public string Content { get; init; } = ""; }
    private sealed record CalculatedMatch(SubjectChapter Source, CorpusChapter Candidate,
        decimal Percent, int Shared, string? Excerpt);
    private sealed class CheckRow { public Guid CheckId { get; init; } public string TargetType { get; init; } = ""; public Guid TargetId { get; init; } public byte Status { get; init; } public byte Outcome { get; init; } public byte IsCurrent { get; init; } public string Algorithm { get; init; } = ""; public decimal? OverallPercent { get; init; } public int SourceWordCount { get; init; } public DateTime CreatedAt { get; init; } public DateTime? CompletedAt { get; init; } public string? ErrorMessage { get; init; } }
    private sealed class MatchRow { public ulong MatchId { get; init; } public Guid SourceChapterId { get; init; } public string SourceChapterTitle { get; init; } = ""; public Guid MatchedNovelId { get; init; } public string MatchedNovelTitle { get; init; } = ""; public Guid MatchedChapterId { get; init; } public ulong MatchedChapterNumber { get; init; } public string MatchedChapterTitle { get; init; } = ""; public decimal SimilarityPercent { get; init; } public ulong SharedShingles { get; init; } public string? SourceExcerpt { get; init; } public string? MatchedExcerpt { get; init; } }
    private sealed class UserState { public byte Role { get; init; } public byte Status { get; init; } }
}
