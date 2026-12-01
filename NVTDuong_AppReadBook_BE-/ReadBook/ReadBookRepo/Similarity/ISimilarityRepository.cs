namespace ReadBookRepo.Similarity;

public interface ISimilarityRepository
{
    Task<SimilarityCheckResult> RunAsync(Guid adminId, string targetType,
        Guid targetId, CancellationToken cancellationToken = default);
    Task<SimilarityCheckResult> GetLatestAsync(string targetType,
        Guid targetId, CancellationToken cancellationToken = default);
}
