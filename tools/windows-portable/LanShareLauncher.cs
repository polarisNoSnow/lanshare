using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Windows.Forms;

/// Flutter 桌面程序运行时必须加载同目录的 flutter_windows.dll 与 data 目录，
/// 无法编译成真正的单文件。这里把整个运行目录压缩后嵌进自身，
/// 首次运行解压到用户目录再启动，分发时只需一个 exe。
///
/// 编译方式见仓库根目录 README.md「打包成单个 exe」一节。
class LanShareLauncher
{
    static int Main()
    {
        try
        {
            string target = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "LanShare", "app");
            string marker = Path.Combine(target, ".payload");

            using (Stream stream = Assembly.GetExecutingAssembly()
                .GetManifestResourceStream("payload.zip"))
            {
                if (stream == null)
                {
                    MessageBox.Show("安装数据缺失，无法启动。", "局域网快传");
                    return 3;
                }

                // 用压缩包长度作为版本标记：重新打包后长度变化即触发重新解压，
                // 避免用户一直跑着旧版本。
                string stamp = stream.Length.ToString();
                bool needsExtract = !File.Exists(marker)
                    || File.ReadAllText(marker).Trim() != stamp;

                if (needsExtract)
                {
                    try
                    {
                        if (Directory.Exists(target)) Directory.Delete(target, true);
                    }
                    catch (IOException)
                    {
                        // 旧版本仍在运行导致文件占用，直接启动已有副本。
                        needsExtract = false;
                    }
                    catch (UnauthorizedAccessException)
                    {
                        needsExtract = false;
                    }

                    if (needsExtract)
                    {
                        Directory.CreateDirectory(target);
                        using (ZipArchive archive = new ZipArchive(stream, ZipArchiveMode.Read))
                        {
                            archive.ExtractToDirectory(target);
                        }
                        File.WriteAllText(marker, stamp);
                    }
                }
            }

            string app = Path.Combine(target, "lanshare_windows.exe");
            if (!File.Exists(app))
            {
                MessageBox.Show("程序文件不完整：" + app, "局域网快传");
                return 4;
            }

            Process.Start(new ProcessStartInfo(app)
            {
                WorkingDirectory = target,
                UseShellExecute = true
            });
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "启动失败");
            return 1;
        }
    }
}