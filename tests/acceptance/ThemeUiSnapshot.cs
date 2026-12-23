// Read-only accessibility witness for an HWND the private-desktop test created.
// No global focus query, input, registry changes, or enumeration of other windows.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Automation;
internal static class ThemeUiSnapshot
{
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);

    static object Property(AutomationElement e, AutomationProperty key)
    {
        object value = e.GetCurrentPropertyValue(key, true);
        return (value == AutomationElement.NotSupported) ? null : value;
    }
    static string Readable(AutomationElement e, AutomationProperty key)
    {
        var v = Property(e, key);
        return v == null ? null : Convert.ToString(v, CultureInfo.InvariantCulture);
    }
    static void WatchMediaName(AutomationElement root, int pid, string output, string id)
    {
        if (!id.StartsWith("node-", StringComparison.Ordinal) ||
            !id.EndsWith("-status", StringComparison.Ordinal) || id.Length > 240)
            throw new InvalidOperationException("Expected a scoped media status AutomationId.");
        var condition = new PropertyCondition(AutomationElement.AutomationIdProperty, id);
        var names = new List<Dictionary<string,object>>();
        string last = null;
        bool ready = false;
        var clock = Stopwatch.StartNew();
        while (clock.ElapsedMilliseconds < 3000)
        {
            try
            {
                var node = root.FindFirst(TreeScope.Descendants, condition);
                if (node != null && node.Current.ProcessId == pid &&
                    node.Current.ControlType == ControlType.StatusBar && !node.Current.IsOffscreen)
                {
                    var current = node.Current.Name;
                    if (!String.IsNullOrEmpty(current) && current != last)
                    {
                        var row = new Dictionary<string,object>();
                        row["elapsed_ms"] = clock.ElapsedMilliseconds;
                        row["name"] = current;
                        names.Add(row);
                        last = current;
                        if (!ready)
                        {
                            using (var f = new FileStream(output + ".ready", FileMode.CreateNew,
                                                          FileAccess.Write, FileShare.Read)) {}
                            ready = true;
                        }
                        if (current.StartsWith("Playing ", StringComparison.Ordinal)) break;
                    }
                }
            }
            catch (ElementNotAvailableException) {} // one fresh lookup after the provider's layout turn
            Thread.Sleep(12);
        }
        if (!ready) throw new InvalidOperationException("No live media status in own test window.");
        using (var f = new StreamWriter(new FileStream(output, FileMode.CreateNew, FileAccess.Write,
                                                     FileShare.None), new UTF8Encoding(false)))
            f.Write(new JavaScriptSerializer().Serialize(names));
    }
    [MTAThread]
    static int Main(string[] args)
    {
        bool tree = args.Length == 4 && args[3] == "--tree";
        bool watchName = args.Length == 5 && args[3] == "--watch-media-name";
        if(args.Length != 3 && !tree && !watchName) return 2;
        long hwnd; int pid;
        if(!Int64.TryParse(args[0], out hwnd) || hwnd <= 0 ||
           !Int32.TryParse(args[1], out pid) || pid <= 0) return 2;
        var old = SetThreadDpiAwarenessContext(new IntPtr(-4));
        try
        {
            var root = AutomationElement.FromHandle(new IntPtr(hwnd));
            if(root == null || root.Current.ProcessId != pid)
                throw new InvalidOperationException("The private-desktop target does not own this HWND.");
            if (watchName)
            {
                WatchMediaName(root, pid, args[2], args[4]);
                return 0;
            }
            var list = new List<Dictionary<string,object>>();
            var nodes = root.FindAll(TreeScope.Descendants, Condition.TrueCondition);
            if(nodes.Count > 8192) throw new InvalidOperationException("Unexpected test tree size.");
            foreach(AutomationElement e in nodes)
            {
                if(e.Current.ProcessId != pid) continue;
                var r = e.Current.BoundingRectangle;
                double[] box = (r.IsEmpty || double.IsInfinity(r.X) || double.IsInfinity(r.Y))
                            ? null : new double[] {r.Left,r.Top,r.Width,r.Height};
                var row = new Dictionary<string,object>();
                row["role"] = e.Current.ControlType.ProgrammaticName;
                row["name"] = e.Current.Name; row["id"] = e.Current.AutomationId;
                row["enabled"] = e.Current.IsEnabled; row["focused"] = e.Current.HasKeyboardFocus;
                row["focusable"] = e.Current.IsKeyboardFocusable;
                row["offscreen"] = e.Current.IsOffscreen; row["box"] = box;
                row["value"] = Readable(e, ValuePattern.ValueProperty);
                row["toggle"] = Readable(e, TogglePattern.ToggleStateProperty);
                row["selected"] = Property(e, SelectionItemPattern.IsSelectedProperty);
                row["scroll_y"] = Property(e, ScrollPattern.VerticalScrollPercentProperty);
                row["runtime_id"] = e.GetRuntimeId();
                if (tree)
                {
                    // This is a read of one already scoped element's immediate
                    // parent, not a desktop walk or global focus query. Keep
                    // cross-process ancestors out of the acceptance snapshot.
                    AutomationElement parent = TreeWalker.RawViewWalker.GetParent(e);
                    row["parent_runtime_id"] = parent != null && parent.Current.ProcessId == pid
                        ? parent.GetRuntimeId() : null;
                    row["scroll_x"] = Property(e, ScrollPattern.HorizontalScrollPercentProperty);
                    row["expand"] = Readable(e, ExpandCollapsePattern.ExpandCollapseStateProperty);
                    row["range_value"] = Property(e, RangeValuePattern.ValueProperty);
                }
                list.Add(row);
            }
            var json = new JavaScriptSerializer(); json.MaxJsonLength = 16 * 1024 * 1024;
            using(var output = new StreamWriter(new FileStream(args[2],FileMode.CreateNew,FileAccess.Write,FileShare.None), new UTF8Encoding(false)))
                output.Write(json.Serialize(list));
            return 0;
        }
        catch(Exception ex)
        {
            try { using (var f = new StreamWriter(new FileStream(args[2]+".error",FileMode.CreateNew,FileAccess.Write,FileShare.None),new UTF8Encoding(false)))
                      f.Write(ex.GetType().FullName+": "+ex.Message); } catch(IOException) {}
            return 1;
        }
        finally { if(old != IntPtr.Zero) SetThreadDpiAwarenessContext(old); }
    }
}
