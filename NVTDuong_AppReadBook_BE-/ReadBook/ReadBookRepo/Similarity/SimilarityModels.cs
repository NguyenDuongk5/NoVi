namespace ReadBookRepo.Similarity;

public sealed record SimilarityMatchResult(ulong MatchId, Guid SourceChapterId,
    string SourceChapterTitle, Guid MatchedNovelId, string MatchedNovelTitle,
    Guid MatchedChapterId, uint MatchedChapterNumber, string MatchedChapterTitle,
    decimal SimilarityPercent, int SharedShingles, string? SourceExcerpt,
    string? MatchedExcerpt);

public sealed record SimilarityCheckResult(Guid? CheckId, string TargetType,
    Guid TargetId, string State, string StateLabel, bool IsCurrent,
    string Algorithm, decimal? OverallPercent, int SourceWordCount,
    DateTime? CreatedAt, DateTime? CompletedAt, string? ErrorMessage,
    IReadOnlyList<SimilarityMatchResult> Matches);
