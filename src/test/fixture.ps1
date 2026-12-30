# Draws made-up DBeaver result panels with the same lines and colours as the real one.
param([string]$Dir)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
function Get-Color([int]$rgb) { [Drawing.Color]::FromArgb(($rgb -shr 16) -band 255, ($rgb -shr 8) -band 255, $rgb -band 255) }
function New-Fixture([string]$Name, [int]$Rows, [int]$First) {
    $b = New-Object Drawing.Bitmap 1200, 700
    $g = [Drawing.Graphics]::FromImage($b)
    $g.TextRenderingHint = 'ClearTypeGridFit'
    $g.Clear((Get-Color 0xF8F8F8))
    $f = New-Object Drawing.Font 'Segoe UI', 12, 'Regular', 'Pixel'
    $ink = [Drawing.Brushes]::Black
    $line = New-Object Drawing.SolidBrush (Get-Color 0x696969)
    $pale = New-Object Drawing.SolidBrush (Get-Color 0xF0F0F0)
    $head = New-Object Drawing.SolidBrush (Get-Color 0xFBFBFB)
    $top = 160; $left = 100; $gutter = 139; $cols = 139, 260, 400, 520
    $g.DrawString('sample_table 1', $f, $ink, 96, 112)
    $g.FillRectangle($head, $left, $top, 900, 27)
    $g.FillRectangle([Drawing.Brushes]::White, $gutter, $top + 28, 861, 420)
    $g.FillRectangle($head, $left, $top + 28, 39, 420)
    $g.FillRectangle($line, $left, $top + 27, 421, 1)
    for ($i = 0; $i -lt 22; $i++) {
        $y = $top + 28 + 19 * $i
        $g.FillRectangle($line, $left, $y + 18, 39, 1)
        $g.FillRectangle($pale, $gutter + 1, $y + 18, 860, 1)
        if ($i -lt $Rows) {
            $g.DrawString([string]($First + $i), $f, $ink, $left + 3, $y + 1)
            $g.DrawString("CODE$i", $f, $ink, 142, $y + 1)
            $g.DrawString("2030010$($i % 10)", $f, $ink, 263, $y + 1)
            $g.DrawString('40', $f, $ink, 498, $y + 1)
        }
    }
    foreach ($x in $cols) { $g.FillRectangle($line, $x, $top, 1, 28); if ($x -ne $gutter) { $g.FillRectangle($pale, $x, $top + 28, 1, 420) } }
    $g.FillRectangle($line, $gutter, $top, 1, 448)
    $n = 0; foreach ($t in 'code', 'day', 'qty') { $g.DrawString($t, $f, $ink, $cols[$n] + 6, $top + 6); $n++ }
    # page size box, row count and run time
    $g.FillRectangle([Drawing.Brushes]::White, 700, 616, 55, 20)
    $g.FillRectangle((New-Object Drawing.SolidBrush (Get-Color 0x838383)), 701, 635, 53, 1)
    $g.DrawString("$Rows   0.012s", $f, $ink, 775, 618)
    $b.Save((Join-Path $Dir "$Name.png")); $g.Dispose(); $b.Dispose()
}
New-Fixture 'grid' 8 1
New-Fixture 'empty' 0 1
New-Fixture 'scrolled' 8 4
$b = New-Object Drawing.Bitmap 600, 400; $g = [Drawing.Graphics]::FromImage($b); $g.Clear([Drawing.Color]::White); $b.Save((Join-Path $Dir 'plain.png'))
