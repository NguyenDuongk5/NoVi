using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using ReadBookRepo.Publishing;
using ReadBookRepo.Similarity;

namespace ReadBookApi.Controllers.Similarity;

[ApiController]
[Authorize(Roles = "2")]
[Route("api/admin/moderation/{type}/{id:guid}/similarity-check")]
public sealed class SimilarityController(ISimilarityRepository repository) : ControllerBase
{
    [HttpGet]
    public Task<IActionResult> Latest(string type, Guid id,
        CancellationToken cancellationToken) => Run(async () =>
            Ok(await repository.GetLatestAsync(type, id, cancellationToken)));

    [HttpPost]
    public Task<IActionResult> RunCheck(string type, Guid id,
        CancellationToken cancellationToken) => Run(async () =>
            Ok(await repository.RunAsync(UserId(), type, id, cancellationToken)));

    private Guid UserId() => Guid.Parse(User.FindFirstValue(ClaimTypes.NameIdentifier)!);
    private static async Task<IActionResult> Run(Func<Task<IActionResult>> action)
    {
        try { return await action(); }
        catch (PublishingException exception)
        { return new ObjectResult(new { message = exception.Message }) { StatusCode = exception.StatusCode }; }
    }
}
