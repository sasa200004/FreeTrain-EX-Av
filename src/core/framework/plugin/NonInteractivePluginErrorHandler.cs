using System;
using System.Collections;
using System.Diagnostics;
using freetrain.framework.plugin;

namespace freetrain.framework
{
    /// <summary>
    /// Records plugin failures during startup without blocking on an ownerless
    /// message box. The complete plugin set contains historical optional
    /// plugins, so one incompatible extension must not prevent the game window
    /// from opening.
    /// </summary>
    public sealed class NonInteractivePluginErrorHandler : PluginErrorHandler
    {
        private readonly ProgressHandler progressHandler;

        public NonInteractivePluginErrorHandler(ProgressHandler progressHandler)
        {
            this.progressHandler = progressHandler;
        }

        public bool OnNameDuplicated(Plugin first, Plugin second, Exception exception)
        {
            Report("Duplicate plugin: " + second.dirName, exception);
            return false;
        }

        public bool OnPluginLoadError(Plugin plugin, Exception exception)
        {
            Report("Plugin load failed: " + plugin.dirName, exception);
            return false;
        }

        public bool OnContributionInitError(Contribution contribution, Exception exception)
        {
            Report("Plugin contribution failed: " + contribution.parent.dirName, exception);
            return false;
        }

        public bool OnContribIDDuplicated(Contribution first, Contribution second, Exception exception)
        {
            Report("Duplicate contribution ID: " + second.id, exception);
            return false;
        }

        public bool OnFinal(IDictionary errorPlugins, int totalErrorCount)
        {
            Report(string.Format(
                "Plugin initialization completed with {0} recoverable error(s).",
                totalErrorCount), null);
            return false;
        }

        private void Report(string context, Exception exception)
        {
            string message = exception == null
                ? context
                : context + Environment.NewLine + exception;

            Trace.WriteLine(message);
            if (progressHandler != null)
                progressHandler(message, 0.0f);
        }
    }
}
