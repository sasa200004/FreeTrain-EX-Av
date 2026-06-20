using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using freetrain.framework;

namespace Driver
{
    public class Driver
    {
        private static readonly string ErrorLogPath = Path.Combine(
            Core.userDataDirectory,
            "startup-error.log");
        private static readonly string TraceLogPath = Path.Combine(
            Core.userDataDirectory,
            "startup-trace.log");

        [STAThread]
        private static void Main(string[] args)
        {
            WriteStartupLog("Main entered");
            string installationDirectory = AppDomain.CurrentDomain.BaseDirectory
                .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

            Core.installationDirectory = installationDirectory;
            Directory.SetCurrentDirectory(installationDirectory);
            Directory.CreateDirectory(Core.userDataDirectory);
            Trace.Listeners.Add(new TextWriterTraceListener(TraceLogPath));
            Trace.AutoFlush = true;
            WriteStartupLog("Installation directory configured");

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += OnThreadException;
            AppDomain.CurrentDomain.UnhandledException += OnUnhandledException;
            WriteStartupLog("Windows Forms configured");

            try
            {
                WriteStartupLog("Constructing MainWindow");
                MainWindow mainWindow = new MainWindow(args, false);
                WriteStartupLog("MainWindow constructed");
                Application.Run(mainWindow);
                WriteStartupLog("Message loop ended");
            }
            catch (Exception exception)
            {
                ReportFatalError("FreeTrain EX Av could not start.", exception);
            }
        }

        private static void OnThreadException(object sender, ThreadExceptionEventArgs args)
        {
            ReportFatalError("FreeTrain EX Av encountered an error.", args.Exception);
        }

        private static void OnUnhandledException(object sender, UnhandledExceptionEventArgs args)
        {
            Exception exception = args.ExceptionObject as Exception
                ?? new Exception(Convert.ToString(args.ExceptionObject));
            WriteErrorLog("Unhandled background exception", exception);
        }

        private static void ReportFatalError(string message, Exception exception)
        {
            WriteErrorLog(message, exception);

            try
            {
                ErrorMessageBox.show(null, message, exception);
            }
            catch
            {
                MessageBox.Show(
                    message + Environment.NewLine + Environment.NewLine + exception,
                    "FreeTrain EX Av",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
            }
        }

        private static void WriteErrorLog(string context, Exception exception)
        {
            try
            {
                string report = string.Format(
                    "[{0:O}] {1}{2}{3}{2}{2}",
                    DateTime.Now,
                    context,
                    Environment.NewLine,
                    exception);
                File.AppendAllText(ErrorLogPath, report, Encoding.UTF8);
            }
            catch
            {
                Debug.WriteLine(exception);
            }
        }

        private static void WriteStartupLog(string message)
        {
            try
            {
                File.AppendAllText(
                    ErrorLogPath,
                    string.Format("[{0:O}] {1}{2}", DateTime.Now, message, Environment.NewLine),
                    Encoding.UTF8);
            }
            catch
            {
                Debug.WriteLine(message);
            }
        }
    }
}
