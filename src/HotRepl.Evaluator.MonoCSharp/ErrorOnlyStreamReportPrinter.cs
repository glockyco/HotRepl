using System.IO;
using Mono.CSharp;

namespace HotRepl.Evaluator.MonoCSharp;

/// <summary>
/// Leaves the diagnostic format to Mono, so it cannot drift from the compiler after an
/// <c>mcs.dll</c> update, and drops warnings, which must not fail a valid submission.
/// </summary>
internal sealed class ErrorOnlyStreamReportPrinter : StreamReportPrinter
{
    public ErrorOnlyStreamReportPrinter(TextWriter writer)
        : base(writer) { }

    // The base printer returns false, and Mono then collects no related symbols for its errors.
    public override bool HasRelatedSymbolSupport => true;

    public override void Print(AbstractMessage msg, bool showFullPath)
    {
        if (msg.IsWarning)
            return;

        base.Print(msg, showFullPath);
    }
}
