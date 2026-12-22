using System;
using System.IO;
using System.Threading;
using System.Windows.Automation;

// Real OS client: run only against a child owned by the private desktop fixture.
internal static class RuneUiAccessProbe
{
    static AutomationElement Button(AutomationElement root, string caption)
    {
        return root.FindFirst(TreeScope.Descendants, new AndCondition(
            new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Button),
            new PropertyCondition(AutomationElement.NameProperty, caption)));
    }
    static string Dump(AutomationElement root)
    {
        var entries = root.FindAll(TreeScope.Descendants, Condition.TrueCondition);
        var lines = new System.Text.StringBuilder();
        foreach (AutomationElement child in entries)
            lines.AppendLine(child.Current.ControlType.ProgrammaticName + " " + child.Current.Name);
        return lines.ToString();
    }
    [MTAThread]
    static int Main(string[] args)
    {
        try
        {
            var root = AutomationElement.FromHandle(new IntPtr(Int64.Parse(args[0])));
            if (root == null || root.Current.ProcessId != Int32.Parse(args[1]))
                throw new InvalidOperationException("Unexpected provider owner.");
            var more = Button(root, "\u0415\u0449\u0451");
            var before = Dump(root);
            File.WriteAllText(args[2], "Before: " + Environment.NewLine + before);
            if (more == null) throw new InvalidOperationException("Named More button is not exposed.");
            object pattern;
            if (!more.TryGetCurrentPattern(InvokePattern.Pattern, out pattern))
                throw new InvalidOperationException("More does not support InvokePattern.");
            File.AppendAllText(args[2], "Pattern: Invoke" + Environment.NewLine);
            ((InvokePattern)pattern).Invoke();
            File.AppendAllText(args[2], "Invoked." + Environment.NewLine);
            string after = "";
            for (int i = 0; i < 30; i++) {
                try { after = Dump(root); } catch (ElementNotAvailableException) { Thread.Sleep(150); continue; }
                if (after.Contains("ControlType.TabItem")) break;
                Thread.Sleep(150);
            }
            File.AppendAllText(args[2], "After Invoke: " + Environment.NewLine + after);
            if (before.Contains("ControlType.TabItem") || !after.Contains("ControlType.TabItem"))
                throw new InvalidOperationException("Invoke did not reach the native feature tabs.");
            File.AppendAllText(args[2], "PASS" + Environment.NewLine);
            return 0;
        } catch(Exception e) {
            File.AppendAllText(args[2], "FAIL: "+e.GetType().FullName+" "+e.ToString()+" HR="+e.HResult.ToString("X8")+Environment.NewLine);
            return 1;
        }
    }
}