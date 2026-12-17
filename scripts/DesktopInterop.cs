using System;
using System.Collections.Generic;
using System.Diagnostics;
using Microsoft.Win32;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

namespace Codex
{
    public static class DesktopWindow
    {
        private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        private struct RECT
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern bool IsIconic(IntPtr hWnd);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int maxCount);

        [DllImport("user32.dll")]
        private static extern IntPtr GetWindow(IntPtr hWnd, uint command);

        [DllImport("user32.dll")]
        private static extern int GetWindowLong(IntPtr hWnd, int index);

        [DllImport("user32.dll")]
        private static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);

        [DllImport("user32.dll")]
        private static extern bool ShowWindowAsync(IntPtr hWnd, int command);

        [DllImport("user32.dll")]
        private static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        private static extern bool BringWindowToTop(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool attach);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool PostMessageW(IntPtr hWnd, uint message, IntPtr wParam, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern IntPtr GetThreadDesktop(uint threadId);

        [DllImport("kernel32.dll")]
        private static extern uint GetCurrentThreadId();

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool GetUserObjectInformation(
            IntPtr handle,
            int index,
            StringBuilder info,
            int length,
            out int needed
        );

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint access, bool inherit, int processId);

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool QueryFullProcessImageName(
            IntPtr process,
            int flags,
            StringBuilder exeName,
            ref int size
        );

        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr handle);

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern IntPtr LoadLibraryExW(string fileName, IntPtr file, uint flags);

        [DllImport("kernel32.dll")]
        private static extern bool FreeLibrary(IntPtr module);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr FindResourceW(IntPtr module, IntPtr name, IntPtr type);

        [DllImport("kernel32.dll")]
        private static extern IntPtr LoadResource(IntPtr module, IntPtr resource);

        [DllImport("kernel32.dll")]
        private static extern IntPtr LockResource(IntPtr resourceData);

        [DllImport("kernel32.dll")]
        private static extern uint SizeofResource(IntPtr module, IntPtr resource);

        public static string GetCurrentDesktopName()
        {
            StringBuilder name = new StringBuilder(256);
            int needed;
            GetUserObjectInformation(
                GetThreadDesktop(GetCurrentThreadId()),
                2,
                name,
                name.Capacity * 2,
                out needed
            );
            return name.ToString();
        }

        public static string GetProcessPath(int processId)
        {
            IntPtr handle = OpenProcess(0x1000, false, processId);
            if (handle == IntPtr.Zero)
            {
                return null;
            }

            try
            {
                StringBuilder path = new StringBuilder(1024);
                int size = path.Capacity;
                if (!QueryFullProcessImageName(handle, 0, path, ref size))
                {
                    return null;
                }
                return path.ToString();
            }
            finally
            {
                CloseHandle(handle);
            }
        }

        public static int[] GetProcessIdsUnderDirectory(string directory)
        {
            List<int> matches = new List<int>();
            if (string.IsNullOrEmpty(directory))
            {
                return matches.ToArray();
            }

            foreach (Process process in Process.GetProcesses())
            {
                try
                {
                    string path = GetProcessPath(process.Id);
                    if (!string.IsNullOrEmpty(path) &&
                        path.StartsWith(directory, StringComparison.OrdinalIgnoreCase))
                    {
                        matches.Add(process.Id);
                    }
                }
                catch
                {
                    // Ignore processes that exit or are inaccessible.
                }
                finally
                {
                    process.Dispose();
                }
            }

            return matches.ToArray();
        }

        public static bool GetRequiresElevation(string exePath)
        {
            if (string.IsNullOrEmpty(exePath) || !System.IO.File.Exists(exePath))
            {
                return false;
            }

            // LOAD_LIBRARY_AS_DATAFILE | LOAD_LIBRARY_AS_IMAGE_RESOURCE
            IntPtr module = LoadLibraryExW(exePath, IntPtr.Zero, 0x22);
            if (module != IntPtr.Zero)
            {
                try
                {
                    for (int resourceId = 1; resourceId <= 16; resourceId++)
                    {
                        IntPtr resource = FindResourceW(module, new IntPtr(resourceId), new IntPtr(24));
                        if (resource == IntPtr.Zero)
                        {
                            continue;
                        }

                        uint size = SizeofResource(module, resource);
                        IntPtr loaded = LoadResource(module, resource);
                        IntPtr data = loaded == IntPtr.Zero ? IntPtr.Zero : LockResource(loaded);
                        if (data == IntPtr.Zero || size == 0)
                        {
                            continue;
                        }

                        int length = (int)Math.Min(size, 1048576u);
                        byte[] buffer = new byte[length];
                        Marshal.Copy(data, buffer, 0, length);
                        string xml = Encoding.UTF8.GetString(buffer);
                        if (xml.IndexOf("requireAdministrator", StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            return true;
                        }
                    }
                }
                catch
                {
                    // Fall through to the AppCompatFlags check.
                }
                finally
                {
                    FreeLibrary(module);
                }
            }

            return HasRunAsAdminLayer(exePath);
        }

        private static bool HasRunAsAdminLayer(string exePath)
        {
            string[] subKeys =
            {
                @"Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers",
                @"SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers",
                @"SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers"
            };
            RegistryKey[] roots =
            {
                Registry.CurrentUser,
                Registry.LocalMachine
            };

            foreach (RegistryKey root in roots)
            {
                foreach (string subKey in subKeys)
                {
                    using (RegistryKey key = root.OpenSubKey(subKey))
                    {
                        if (key == null)
                        {
                            continue;
                        }

                        object value = key.GetValue(exePath);
                        if (value != null &&
                            value.ToString().IndexOf("RUNASADMIN", StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            return true;
                        }
                    }
                }
            }

            return false;
        }

        public static IntPtr FindWindow(int targetProcessId, string titlePattern)
        {
            Regex regex = null;
            if (!string.IsNullOrEmpty(titlePattern))
            {
                regex = new Regex(
                    titlePattern,
                    RegexOptions.IgnoreCase | RegexOptions.CultureInvariant,
                    TimeSpan.FromMilliseconds(250)
                );
            }

            IntPtr best = IntPtr.Zero;
            long bestScore = long.MinValue;

            EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
            {
                uint processId;
                GetWindowThreadProcessId(hWnd, out processId);
                if (processId != (uint)targetProcessId || !IsWindowVisible(hWnd))
                {
                    return true;
                }

                string title = ReadTitle(hWnd);
                if (string.IsNullOrEmpty(title))
                {
                    return true;
                }

                if (regex != null)
                {
                    try
                    {
                        if (!regex.IsMatch(title))
                        {
                            return true;
                        }
                    }
                    catch (RegexMatchTimeoutException)
                    {
                        return true;
                    }
                }

                long score = 0;
                if (GetWindow(hWnd, 4) == IntPtr.Zero)
                {
                    score += 1000000000000L;
                }

                int extendedStyle = GetWindowLong(hWnd, -20);
                if ((extendedStyle & 0x00000080) == 0)
                {
                    score += 100000000000L;
                }

                if (!IsIconic(hWnd))
                {
                    score += 10000000000L;
                }

                RECT rect;
                if (GetWindowRect(hWnd, out rect))
                {
                    long width = Math.Max(0, (long)rect.Right - rect.Left);
                    long height = Math.Max(0, (long)rect.Bottom - rect.Top);
                    score += Math.Min(width, 10000) * Math.Min(height, 10000);
                }

                if (score > bestScore)
                {
                    bestScore = score;
                    best = hWnd;
                }

                return true;
            }, IntPtr.Zero);

            return best;
        }

        public static string GetTitle(IntPtr hWnd)
        {
            return ReadTitle(hWnd);
        }

        public static bool RequestClose(IntPtr hWnd)
        {
            return PostMessageW(hWnd, 0x0010, IntPtr.Zero, IntPtr.Zero);
        }

        public static bool Activate(IntPtr hWnd)
        {
            ShowWindowAsync(hWnd, IsIconic(hWnd) ? 9 : 5);
            SetForegroundWindow(hWnd);
            if (GetForegroundWindow() == hWnd)
            {
                return true;
            }

            IntPtr foreground = GetForegroundWindow();
            uint ignored;
            uint foregroundThread = foreground == IntPtr.Zero
                ? 0
                : GetWindowThreadProcessId(foreground, out ignored);
            uint currentThread = GetCurrentThreadId();
            bool attached = false;

            if (foregroundThread != 0 && foregroundThread != currentThread)
            {
                attached = AttachThreadInput(currentThread, foregroundThread, true);
            }

            try
            {
                BringWindowToTop(hWnd);
                SetForegroundWindow(hWnd);
            }
            finally
            {
                if (attached)
                {
                    AttachThreadInput(currentThread, foregroundThread, false);
                }
            }

            return GetForegroundWindow() == hWnd;
        }

        private static string ReadTitle(IntPtr hWnd)
        {
            StringBuilder title = new StringBuilder(512);
            GetWindowText(hWnd, title, title.Capacity);
            return title.ToString();
        }
    }
}
