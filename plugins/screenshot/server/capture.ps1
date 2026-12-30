# Reads one JSON request from $env:SHOT_REQUEST, prints one JSON result.
# Capture only: no input simulation, no command execution.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

try {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;

public class WinInfo {
    public long handle; public string title; public string process; public int pid; public bool minimized; public bool dialog; public int area;
}

public class Mark { public Rectangle r; public string label, side; public bool cell; }

// A DBeaver result grid found by its lines (light theme). Pixels of the image it was found in.
public class Grid {
    public int gutterLeft, headerTop;
    public List<int> cols = new List<int>();   // vertical lines; column n lies between cols[n-1] and cols[n]
    public List<int> rows = new List<int>();   // horizontal lines; row n lies between rows[n-1] and rows[n]
    public bool lastColumnCut, lastRowCut;
    public bool scrolled;                      // the first visible row is not number 1
    public int bottom;
    public void Move(int dx, int dy) {
        gutterLeft += dx; headerTop += dy;
        for (int i = 0; i < cols.Count; i++) cols[i] += dx;
        for (int i = 0; i < rows.Count; i++) rows[i] += dy;
    }
}

public static class Shot {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int L, T, R, B; }

    delegate bool EnumProc(IntPtr h, IntPtr p);
    delegate bool MonProc(IntPtr m, IntPtr dc, ref RECT r, IntPtr p);

    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, MonProc cb, IntPtr p);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out RECT r, int n);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int n);

    static void Dpi() { SetThreadDpiAwarenessContext(new IntPtr(-4)); }

    // Front-to-back order, so the first match is the topmost window.
    public static List<WinInfo> Windows() {
        List<WinInfo> res = new List<WinInfo>();
        EnumWindows(delegate(IntPtr h, IntPtr p) {
            if (!IsWindowVisible(h)) return true;
            int cloaked = 0;
            DwmGetWindowAttribute(h, 14, out cloaked, 4);
            if (cloaked != 0) return true;
            StringBuilder sb = new StringBuilder(512);
            GetWindowText(h, sb, 512);
            if (sb.Length == 0) return true;
            uint pid; GetWindowThreadProcessId(h, out pid);
            string name = "";
            try { name = System.Diagnostics.Process.GetProcessById((int)pid).ProcessName; } catch { }
            WinInfo w = new WinInfo();
            w.handle = h.ToInt64(); w.title = sb.ToString(); w.process = name; w.pid = (int)pid; w.minimized = IsIconic(h);
            w.dialog = GetWindow(h, 4) != IntPtr.Zero;
            RECT r; if (GetWindowRect(h, out r)) w.area = Math.Max(0, (r.R - r.L) * (r.B - r.T));
            res.Add(w);
            return true;
        }, IntPtr.Zero);
        return res;
    }

    static List<RECT> Monitors() {
        List<RECT> res = new List<RECT>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr m, IntPtr dc, ref RECT r, IntPtr p) {
            res.Add(r); return true;
        }, IntPtr.Zero);
        return res;
    }

    // monitor 0 = the whole virtual desktop, 1..n = a single monitor
    public static Bitmap Desktop(int monitor) {
        Dpi();
        int x, y, w, h;
        if (monitor <= 0) {
            x = GetSystemMetrics(76); y = GetSystemMetrics(77); w = GetSystemMetrics(78); h = GetSystemMetrics(79);
        } else {
            List<RECT> ms = Monitors();
            if (monitor > ms.Count) throw new Exception("Monitor " + monitor + " not found; " + ms.Count + " available.");
            RECT r = ms[monitor - 1];
            x = r.L; y = r.T; w = r.R - r.L; h = r.B - r.T;
        }
        Bitmap bmp = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        using (Graphics g = Graphics.FromImage(bmp)) g.CopyFromScreen(x, y, 0, 0, new Size(w, h));
        return bmp;
    }

    public static Bitmap Window(long handle) {
        Dpi();
        IntPtr h = new IntPtr(handle);
        bool wasMin = IsIconic(h);
        if (wasMin) { ShowWindow(h, 4); System.Threading.Thread.Sleep(600); }
        try {
            RECT r;
            if (!GetWindowRect(h, out r)) throw new Exception("Window no longer exists.");
            int w = r.R - r.L, ht = r.B - r.T;
            if (w <= 0 || ht <= 0) throw new Exception("Window has no visible area.");
            using (Bitmap full = new Bitmap(w, ht, PixelFormat.Format24bppRgb)) {
                using (Graphics g = Graphics.FromImage(full)) {
                    IntPtr dc = g.GetHdc();
                    bool ok;
                    try { ok = PrintWindow(h, dc, 2); } finally { g.ReleaseHdc(dc); }
                    if (!ok) throw new Exception("Windows refused to capture this window (it may run as administrator).");
                }
                // Trim the invisible resize border around the window.
                RECT v; Rectangle crop = new Rectangle(0, 0, w, ht);
                if (DwmGetWindowAttribute(h, 9, out v, Marshal.SizeOf(typeof(RECT))) == 0) {
                    Rectangle c = Rectangle.Intersect(crop, new Rectangle(v.L - r.L, v.T - r.T, v.R - v.L, v.B - v.T));
                    if (c.Width > 0 && c.Height > 0) crop = c;
                }
                return full.Clone(crop, full.PixelFormat);
            }
        } finally {
            if (wasMin) ShowWindow(h, 7);
        }
    }

    // Kept under the size at which the model's image input is shrunk again,
    // so pixel positions it reads from the preview map back exactly.
    public static double Scale(Bitmap src) {
        double s = Math.Min(1.0, 1568.0 / Math.Max(src.Width, src.Height));
        return Math.Min(s, Math.Sqrt(1150000.0 / ((double)src.Width * src.Height)));
    }

    // Preview pixels to full-size pixels, clipped to the image.
    static Rectangle Area(Bitmap bmp, double x, double y, double w, double h) {
        double s = Scale(bmp);
        Rectangle r = Rectangle.Intersect(
            new Rectangle(0, 0, bmp.Width, bmp.Height),
            Rectangle.Round(new RectangleF((float)(x / s), (float)(y / s), (float)(w / s), (float)(h / s))));
        if (r.Width < 2 || r.Height < 2) throw new Exception("Box is outside the image.");
        return r;
    }

    public static Rectangle Region(Bitmap bmp, double x, double y, double w, double h) { return Area(bmp, x, y, w, h); }

    public static Bitmap Cut(Bitmap bmp, Rectangle r) { return bmp.Clone(r, PixelFormat.Format24bppRgb); }

    const int Line = 0x696969;

    // Grid lines are 696969, or a0a0a0 around the focused column.
    static bool DarkGrey(int v) { return (v & 255) == (v >> 8 & 255) && (v & 255) == (v >> 16) && (v & 255) <= 0xB4; }

    static int[] Pixels(Bitmap bmp) {
        BitmapData d = bmp.LockBits(new Rectangle(0, 0, bmp.Width, bmp.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
        int[] a = new int[bmp.Width * bmp.Height];
        try { for (int y = 0; y < bmp.Height; y++) Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), a, y * bmp.Width, bmp.Width); }
        finally { bmp.UnlockBits(d); }
        for (int i = 0; i < a.Length; i++) a[i] &= 0xFFFFFF;
        return a;
    }

    static bool Near(int a, int b) { return Near(a, b, 24); }

    static bool Near(int a, int b, int d) {
        return Math.Abs((a >> 16) - (b >> 16)) < d && Math.Abs((a >> 8 & 255) - (b >> 8 & 255)) < d && Math.Abs((a & 255) - (b & 255)) < d;
    }

    // Null when no grid is found. The tallest one wins when there are several.
    public static Grid FindGrid(Bitmap bmp) {
        int W = bmp.Width, H = bmp.Height;
        int[] a = Pixels(bmp);
        Grid best = null; int bestLen = 0;
        for (int x = 14; x < W - 5; x++) {
            for (int y = 0; y < H; y++) {
                if (a[y * W + x] != Line) continue;
                int y0 = y;
                while (y < H && a[y * W + x] == Line) y++;
                if (y - y0 < 40 || y - y0 <= bestLen) continue;
                Grid g = GridAt(a, W, H, x, y0, y);
                if (g != null) { best = g; bestLen = y - y0; }
            }
        }
        return best;
    }

    // x = the line right of the row numbers, running from y0 to y1.
    static Grid GridAt(int[] a, int W, int H, int x, int y0, int y1) {
        Grid g = new Grid();
        int hb = y0;
        while (hb < y1 && a[hb * W + x - 3] == a[y0 * W + x - 3]) hb++;
        if (hb >= y1 - 5 || hb - y0 < 10) return null;
        // The line under the header takes the connection's colour, so it may not be grey.
        int under = a[hb * W + x - 3];
        int first = hb;
        while (first + 1 < y1 && a[(first + 1) * W + x - 3] == under) first++;
        if (first - hb > 4) return null;
        List<int> lines = new List<int>();
        lines.Add(first);
        for (int y = first + 1; y < y1; y++)
            if (a[y * W + x - 3] == Line && a[y * W + x - 8] == Line && a[y * W + x - 12] == Line) lines.Add(y);
        if (lines.Count < 2) return null;
        int rh = lines[1] - lines[0];
        // Without the header, the first band is no taller than a row.
        if (rh < 10 || hb - y0 <= rh) return null;
        for (int i = 2; i < lines.Count; i++) if (Math.Abs(lines[i] - lines[i - 1] - rh) > 1) return null;
        g.headerTop = y0; g.bottom = y1;
        int left = x - 3;
        while (left > 0 && a[lines[1] * W + left - 1] == Line) left--;
        g.gutterLeft = left;

        // Data rows are the ones with a number in front.
        g.rows.Add(lines[0]);
        bool ended = false;
        for (int i = 1; i < lines.Count && !ended; i++) {
            if (Blank(a, W, left + 1, x - 2, lines[i - 1] + 1, lines[i] - 1)) ended = true;
            else g.rows.Add(lines[i]);
        }
        if (!ended) {
            int last = lines[lines.Count - 1] + 1, end = Math.Min(H, last + rh - 1);
            if (end - last > 5 && !Blank(a, W, left + 1, x - 2, last, end)) g.lastRowCut = true;
        }

        // "1" is much narrower than any other row number.
        if (g.rows.Count > 1) g.scrolled = InkWidth(a, W, left + 1, x - 2, g.rows[0] + 2, g.rows[1] - 1) > rh * 0.24;

        // The line under the header ends where the columns end.
        int right = x + 1;
        while (right < W && (a[hb * W + right] == under || DarkGrey(a[hb * W + right]))) right++;
        g.cols.Add(x);
        for (int c = x + 5; c < right; c++) {
            int v = a[(y0 + 2) * W + c];
            if (!DarkGrey(v)) continue;
            bool same = true;
            for (int y = y0 + 2; y < hb && same; y++) same = a[y * W + c] == v;
            if (!same) continue;
            if (c - g.cols[g.cols.Count - 1] <= 2) g.cols[g.cols.Count - 1] = c; else g.cols.Add(c);
        }
        if (right - g.cols[g.cols.Count - 1] > 4) { g.cols.Add(right - 1); g.lastColumnCut = true; }
        return g.cols.Count < 2 ? null : g;
    }

    static int InkWidth(int[] a, int W, int x0, int x1, int y0, int y1) {
        int l = -1, r = -2, bg = a[y0 * W + x0];
        for (int x = x0; x < x1; x++) for (int y = y0; y < y1; y++) if (!Near(a[y * W + x], bg, 40)) { if (l < 0) l = x; r = x; }
        return r - l + 1;
    }

    static bool Blank(int[] a, int W, int x0, int x1, int y0, int y1) {
        for (int y = y0; y < y1; y++) for (int x = x0; x < x1; x++) if (!Near(a[y * W + x], a[y0 * W + x0])) return false;
        return true;
    }

    // Result tab, filter bar, side tabs and the filled part of the grid.
    public static Rectangle ResultArea(Bitmap bmp, Grid g) {
        double k = g.rows.Count > 1 ? (g.rows[1] - g.rows[0]) / 19.0 : 1;
        int l = g.gutterLeft - (int)(29 * k), t = g.headerTop - (int)(56 * k);
        int r = Math.Max(g.cols[g.cols.Count - 1] + 6, l + (int)(440 * k)), b = g.rows[g.rows.Count - 1] + 6;
        return Rectangle.Intersect(new Rectangle(0, 0, bmp.Width, bmp.Height), Rectangle.FromLTRB(l, t, r, b));
    }

    // Row count and run time: what follows the page size box in the bar under the grid. Empty when not found.
    public static Rectangle StatusArea(Bitmap bmp, Grid g) {
        int W = bmp.Width, H = bmp.Height;
        int[] a = Pixels(bmp);
        double k = g.rows.Count > 1 ? (g.rows[1] - g.rows[0]) / 19.0 : 1;
        // The box is white with a dark line at its foot.
        int h = (int)(18 * k);
        for (int y = g.bottom + h; y < Math.Min(H - 4, g.bottom + (int)(60 * k)); y++) {
            for (int x = g.gutterLeft; x < W; x++) {
                int c = a[y * W + x], from = x;
                if (!DarkGrey(c)) continue;
                while (x + 1 < W && a[y * W + x + 1] == c) x++;
                if (x - from < 35 * k || x - from > 80 * k) continue;
                bool box = true;
                for (int v = y - h + 2; v < y - 2 && box; v++) box = Near(a[v * W + from + 1], 0xFFFFFF, 4) && Near(a[v * W + x - 1], 0xFFFFFF, 4);
                if (!box) continue;
                int start = x + (int)(5 * k), top = y - h - (int)(4 * k), end = start, bg = a[(y + 2) * W + start];
                for (int q = start; q < W && q - end < 40 * k; q++)
                    for (int v = top; v < y + 3; v++) if (!Near(a[v * W + q], bg)) { end = q; break; }
                if (end > start + 5) return Rectangle.FromLTRB(start, top, Math.Min(W, end + 4), y + 4);
            }
        }
        return Rectangle.Empty;
    }

    // Adds a strip under the image; positions in the image stay the same.
    public static Bitmap Below(Bitmap bmp, Bitmap strip) {
        Bitmap b = new Bitmap(Math.Max(bmp.Width, strip.Width + 4), bmp.Height + strip.Height + 4, PixelFormat.Format24bppRgb);
        using (Graphics g = Graphics.FromImage(b)) {
            g.Clear(Color.White);
            g.DrawImage(bmp, new Rectangle(0, 0, bmp.Width, bmp.Height), 0, 0, bmp.Width, bmp.Height, GraphicsUnit.Pixel);
            g.DrawImage(strip, new Rectangle(4, bmp.Height + 2, strip.Width, strip.Height), 0, 0, strip.Width, strip.Height, GraphicsUnit.Pixel);
        }
        bmp.Dispose(); strip.Dispose();
        return b;
    }

    // Row 0 = the header. No row = the whole column, no column = the whole row.
    public static Rectangle Cell(Grid g, int row, int rowTo, int col, int colTo) {
        int nr = g.rows.Count - 1, nc = g.cols.Count - 1;
        if (row < 0) { row = 0; rowTo = nr; } else if (rowTo < 0) rowTo = row;
        if (col < 0) { col = 1; colTo = nc; } else if (colTo < 0) colTo = col;
        if (rowTo < row || rowTo > nr || col < 1 || colTo < col || colTo > nc)
            throw new Exception("No such cell: the visible grid has rows 1-" + nr + " and columns 1-" + nc + ".");
        int top = row == 0 ? g.headerTop : g.rows[row - 1];
        return Rectangle.FromLTRB(g.cols[col - 1] - 1, top - 1, g.cols[colTo] + 2, g.rows[rowTo] + 2);
    }

    // A box given in the source image's preview pixels, on a crop of it (left, top = its corner in full-size pixels).
    public static Mark BoxMark(Bitmap crop, double srcScale, int left, int top, double x, double y, double w, double h, string label, string side) {
        return NewMark(crop, Rectangle.Round(new RectangleF((float)(x / srcScale) - left, (float)(y / srcScale) - top, (float)(w / srcScale), (float)(h / srcScale))), label, side, false);
    }

    public static Mark CellMark(Bitmap bmp, Rectangle r, string label, string side) { return NewMark(bmp, r, label, side, true); }

    static Mark NewMark(Bitmap bmp, Rectangle r, string label, string side, bool cell) {
        Mark m = new Mark();
        m.r = Rectangle.Intersect(r, new Rectangle(0, 0, bmp.Width, bmp.Height));
        if (m.r.Width < 2 || m.r.Height < 2) throw new Exception("Box is outside the image.");
        m.label = label; m.side = side; m.cell = cell;
        return m;
    }

    static PointF Place(Rectangle r, SizeF z, string side) {
        float mid = r.Top + (r.Height - z.Height) / 2;
        switch (side) {
            case "below": return new PointF(r.Left, r.Bottom);
            case "left": return new PointF(r.Left - z.Width, mid);
            case "right": return new PointF(r.Right, mid);
            case "inside": return new PointF(r.Right - z.Width, mid);
            case "inside-left": return new PointF(r.Left, mid);
            default: return new PointF(r.Left, r.Top - z.Height);
        }
    }

    // True when the label would hide nothing but plain background.
    static bool Free(int[] a, int W, int H, PointF p, SizeF z, Rectangle box) {
        int x0 = (int)p.X, y0 = (int)p.Y, x1 = (int)Math.Ceiling(p.X + z.Width), y1 = (int)Math.Ceiling(p.Y + z.Height);
        if (x0 < 0 || y0 < 0 || x1 > W || y1 > H) return false;
        for (int y = y0; y < y1; y++) {
            int bg = -1;
            for (int x = x0; x < x1; x++) {
                bool edge = box.Contains(x, y) && (x < box.Left + 3 || x >= box.Right - 3 || y < box.Top + 3 || y >= box.Bottom - 3);
                if (edge) continue;
                int v = a[y * W + x];
                if (v == 0xFF0000) return false;
                if (bg < 0) bg = v; else if (!Near(v, bg)) return false;
            }
        }
        return true;
    }

    // Boxes first, then labels, so that a label also avoids every box.
    // Returns the image to go on with: the same one, or a wider copy when a label needed room.
    public static Bitmap DrawMarks(Bitmap bmp, Mark[] marks) {
        double s = Scale(bmp);
        int t = Math.Max(3, (int)Math.Round(3 / s)), margin = bmp.Width;
        using (Graphics g = Graphics.FromImage(bmp))
        using (Pen pen = new Pen(Color.Red, t)) {
            pen.Alignment = PenAlignment.Inset;
            foreach (Mark m in marks) g.DrawRectangle(pen, m.r);
        }
        foreach (Mark m in marks) if (!String.IsNullOrEmpty(m.label)) bmp = Label(bmp, m, s, margin);
        return bmp;
    }

    // A label never covers content: a requested side is only tried first.
    static Bitmap Label(Bitmap bmp, Mark m, double s, int margin) {
        List<string> order = new List<string>();
        if (!String.IsNullOrEmpty(m.side)) order.Add(m.side);
        order.AddRange(m.cell
            ? new string[] { "inside", "inside-left", "right", "left", "above", "below" }
            : new string[] { "above", "below", "right", "left", "inside", "inside-left" });
        int[] a = Pixels(bmp);
        foreach (int px in new int[] { 16, 13, 11 }) {
            float size = (float)(px / s);
            SizeF z = Measure(bmp, m.label, size);
            foreach (string o in order) {
                PointF p = Place(m.r, z, o);
                if (Free(a, bmp.Width, bmp.Height, p, z, m.r)) { Write(bmp, m.label, size, p, z); return bmp; }
            }
        }
        // No empty spot: use a margin on the right, as level with the box as earlier labels allow.
        float small = (float)(13 / s);
        SizeF n = Measure(bmp, m.label, small);
        int need = margin + (int)Math.Ceiling(n.Width) + 8;
        if (need > bmp.Width) {
            Bitmap wide = new Bitmap(need, bmp.Height, PixelFormat.Format24bppRgb);
            using (Graphics g = Graphics.FromImage(wide)) {
                g.Clear(Color.White);
                g.DrawImage(bmp, new Rectangle(0, 0, bmp.Width, bmp.Height), 0, 0, bmp.Width, bmp.Height, GraphicsUnit.Pixel);
            }
            bmp.Dispose();
            bmp = wide;
            a = Pixels(bmp);
        }
        float mid = Math.Max(0, Math.Min(m.r.Top + (m.r.Height - n.Height) / 2, bmp.Height - n.Height));
        for (int d = 0; d < bmp.Height; d++) {
            foreach (int sign in new int[] { 1, -1 }) {
                PointF p = new PointF(margin + 4, mid + sign * d);
                if (Free(a, bmp.Width, bmp.Height, p, n, Rectangle.Empty)) { Write(bmp, m.label, small, p, n); return bmp; }
            }
        }
        throw new Exception("No room for the label '" + m.label + "'. Use fewer or shorter labels.");
    }

    static void Write(Bitmap bmp, string label, float size, PointF p, SizeF z) {
        using (Graphics g = Graphics.FromImage(bmp))
        using (Font f = LabelFont(size)) {
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            g.FillRectangle(Brushes.Red, p.X, p.Y, z.Width, z.Height);
            g.DrawString(label, f, Brushes.White, p.X, p.Y);
        }
    }

    static Font LabelFont(float size) { return new Font("Segoe UI", size, FontStyle.Bold, GraphicsUnit.Pixel); }

    static SizeF Measure(Bitmap bmp, string label, float size) {
        using (Graphics g = Graphics.FromImage(bmp))
        using (Font f = LabelFont(size)) {
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            return g.MeasureString(label, f);
        }
    }

    // Smaller copy for the model to look at; the file on disk stays full size.
    public static byte[] Preview(Bitmap src) {
        double s = Scale(src);
        int w = Math.Max(1, (int)(src.Width * s)), h = Math.Max(1, (int)(src.Height * s));
        using (Bitmap b = new Bitmap(w, h, PixelFormat.Format24bppRgb))
        using (System.IO.MemoryStream ms = new System.IO.MemoryStream()) {
            using (Graphics g = Graphics.FromImage(b)) {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(src, 0, 0, w, h);
            }
            b.Save(ms, ImageFormat.Png);
            return ms.ToArray();
        }
    }
}
'@

    $req = $env:SHOT_REQUEST | ConvertFrom-Json

    if ($req.action -eq 'list') {
        $result = @{ windows = @([Shot]::Windows()) }
    }
    else {
        $label = $null
        $others = @()
        if ($req.action -eq 'desktop') {
            $bmp = [Shot]::Desktop([int]$req.monitor)
        }
        elseif ($req.source) {
            $file = New-Object System.Drawing.Bitmap([string]$req.source)
            try { $bmp = [Shot]::Cut($file, (New-Object System.Drawing.Rectangle(0, 0, $file.Width, $file.Height))) }
            finally { $file.Dispose() }
        }
        else {
            $all = @([Shot]::Windows())
            if ($req.handle) {
                $found = @($all | Where-Object { $_.handle -eq [long]$req.handle })
            }
            else {
                $q = [string]$req.query
                $cmp = [StringComparison]::OrdinalIgnoreCase
                $found = @($all | Where-Object { $_.process.IndexOf($q, $cmp) -ge 0 -or $_.title.IndexOf($q, $cmp) -ge 0 })
            }
            if ($found.Count -eq 0) { throw 'No open window matches. Use list_windows to see what is open.' }
            # A dialog or small popup in front must not be taken for the app itself.
            $main = @($found | Where-Object { -not $_.dialog })
            if ($main.Count -eq 0) { $main = $found }
            $max = ($main | Measure-Object -Property area -Maximum).Maximum
            $label = @($main | Where-Object { $_.minimized -or $_.area -ge $max / 2 })[0]
            $seen = $false
            $others = @(foreach ($w in $found) {
                if ($w.handle -eq $label.handle) { $seen = $true; continue }
                @{ handle = $w.handle; title = $w.title; process = $w.process; inFront = (-not $seen -and $w.pid -eq $label.pid) }
            })
            $bmp = [Shot]::Window($label.handle)
        }
        try {
            $png = [System.Drawing.Imaging.ImageFormat]::Png
            $path = [string]$req.source
            if (-not $path) { $path = $req.path; $bmp.Save($path, $png) }
            $full = $null; $marked = $null; $grid = $null
            $scale = [Shot]::Scale($bmp)
            $left = 0; $top = 0; $strip = $null; $status = $null
            if ($req.region -or $req.resultOnly) {
                if ($req.region) {
                    $area = [Shot]::Region($bmp, $req.region.x, $req.region.y, $req.region.width, $req.region.height)
                }
                else {
                    $grid = [Shot]::FindGrid($bmp)
                    if (-not $grid) { throw "No DBeaver result grid found. The image is saved as $path; crop it by pixels." }
                    $area = [Shot]::ResultArea($bmp, $grid)
                    if ($req.withStatus) {
                        $bar = [Shot]::StatusArea($bmp, $grid)
                        $status = -not $bar.IsEmpty
                        if ($status) { $strip = [Shot]::Cut($bmp, $bar) }
                    }
                }
                $full = @{ path = $path; width = $bmp.Width; height = $bmp.Height }
                $part = [Shot]::Cut($bmp, $area)
                $bmp.Dispose()
                $bmp = $part
                if ($strip) { $bmp = [Shot]::Below($bmp, $strip) }
                $left = $area.X; $top = $area.Y
                $path = $req.cropPath
                $bmp.Save($path, $png)
            }
            if ($grid) { $grid.Move(-$left, -$top) } else { $grid = [Shot]::FindGrid($bmp) }
            if ($req.boxes) {
                $marks = @(foreach ($b in $req.boxes) {
                    if ($null -ne $b.row -or $null -ne $b.column) {
                        if (-not $grid) { throw 'No DBeaver result grid with its header found in this image; give the box as x, y, width, height.' }
                        if ($b.row -gt 0 -and $grid.scrolled) { throw 'The grid is scrolled: its first visible row is not number 1, so row numbers would be off. Scroll it to the top and capture again, or give the box as x, y, width, height.' }
                        $n = @(@($b.row, $b.row_to, $b.column, $b.column_to) | ForEach-Object { if ($null -eq $_) { -1 } else { [int]$_ } })
                        [Shot]::CellMark($bmp, [Shot]::Cell($grid, $n[0], $n[1], $n[2], $n[3]), [string]$b.label, [string]$b.label_position)
                    }
                    else {
                        [Shot]::BoxMark($bmp, $scale, $left, $top, $b.x, $b.y, $b.width, $b.height, [string]$b.label, [string]$b.label_position)
                    }
                })
                $bmp = [Shot]::DrawMarks($bmp, [Mark[]]$marks)
                $marked = [regex]::Replace($path, '\.png$', '-marked.png', 'IgnoreCase')
                $bmp.Save($marked, $png)
            }
            $gridInfo = $null
            if ($grid) {
                $gridInfo = @{
                    rows = $grid.rows.Count - 1; columns = $grid.cols.Count - 1
                    scrolled = $grid.scrolled; lastRowCut = $grid.lastRowCut; lastColumnCut = $grid.lastColumnCut
                }
            }
            $result = @{
                path = $path; width = $bmp.Width; height = $bmp.Height
                full = $full; marked = $marked; grid = $gridInfo; status = $status
                window = $label; others = $others
                previewWidth = [int][Math]::Floor($bmp.Width * [Shot]::Scale($bmp))
                previewHeight = [int][Math]::Floor($bmp.Height * [Shot]::Scale($bmp))
                preview = [Convert]::ToBase64String([Shot]::Preview($bmp))
            }
        }
        finally { $bmp.Dispose() }
    }
}
catch {
    $e = $_.Exception
    while ($e.InnerException) { $e = $e.InnerException }
    $result = @{ error = $e.Message }
}

[Console]::Out.Write(($result | ConvertTo-Json -Depth 5 -Compress))
