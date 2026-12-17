// A shortcut for the isolated, offline game copy. Keep all launch options local to this process.
using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

static class PlayBmx
{
    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            string root = AppDomain.CurrentDomain.BaseDirectory;
            string game = Path.Combine(root, "build", "BMX-Play");
            string profile = Path.Combine(root, "build", "BMX-Profile");
            foreach (string relative in new[] {
                "ReSkateLauncher.exe", "ReSkate.dll", "Skate.exe", "Data/layout.toc",
                "Mods/BMX/reskate-plugin.json", "Mods/BMX/plugin/main.lua", "Mods/BMX/layout.toc"
            })
            {
                if (!File.Exists(Path.Combine(game, relative)))
                    throw new FileNotFoundException("The offline BMX installation is missing " + relative +
                        ". Keep this shortcut in the ReSkate project folder.");
            }
            string options = "--no-gui --no-update --offline --no-discord --dev-data-root \"" + profile + "\"";
            if (Array.IndexOf(args, "--windowed") >= 0)
                options += " --windowed --width 1280 --height 720";
            var launch = new ProcessStartInfo(Path.Combine(game, "ReSkateLauncher.exe"), options) {
                UseShellExecute = false, WorkingDirectory = game
            };
            launch.EnvironmentVariables.Remove("RESKATE_STARTUP_COMMANDS");
            launch.EnvironmentVariables.Remove("RESKATE_BMX_LOCAL_PROFILE");
            launch.EnvironmentVariables.Remove("RESKATE_DATA_ROOT");
            launch.EnvironmentVariables["RESKATE_OFFLINE_LOCAL_SETTINGS"] = "1";
            if (Array.IndexOf(args, "--check") >= 0) return 0;
            using (Process child = Process.Start(launch))
            {
                if (child == null) throw new InvalidOperationException("ReSkate could not start.");
                child.WaitForExit();
                return child.ExitCode;
            }
        }
        catch (Exception ex)
        {
            if (Array.IndexOf(args, "--check") < 0)
                MessageBox.Show(ex.Message, "ReSkate BMX", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
