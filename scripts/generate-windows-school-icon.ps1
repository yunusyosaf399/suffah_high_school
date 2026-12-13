param(
 [string]$Source='assets/icon/app_icon.png',
 [string]$Output='windows/runner/resources/app_icon.ico'
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$sourceImage=[System.Drawing.Image]::FromFile((Resolve-Path $Source).Path)
$sizes=@(16,24,32,48,64,128,256)
$images=[System.Collections.Generic.List[byte[]]]::new()
try {
 foreach($size in $sizes){
  $bitmap=[System.Drawing.Bitmap]::new($size,$size,[System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
  $memory=[System.IO.MemoryStream]::new()
  try{
   $graphics.Clear([System.Drawing.Color]::Transparent)
   $graphics.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
   $graphics.PixelOffsetMode=[System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
   $scale=[Math]::Min($size/$sourceImage.Width,$size/$sourceImage.Height)
   $w=[Math]::Max(1,[int]($sourceImage.Width*$scale))
   $h=[Math]::Max(1,[int]($sourceImage.Height*$scale))
   $graphics.DrawImage($sourceImage,[int](($size-$w)/2),[int](($size-$h)/2),$w,$h)
   $bitmap.Save($memory,[System.Drawing.Imaging.ImageFormat]::Png)
   $images.Add($memory.ToArray())
  }finally{$memory.Dispose();$graphics.Dispose();$bitmap.Dispose()}
 }
}finally{$sourceImage.Dispose()}
# ICO directory with a PNG payload per resolution (supported on Windows 10/11).
$full=[System.IO.Path]::GetFullPath($Output)
New-Item -ItemType Directory -Path ([System.IO.Path]::GetDirectoryName($full)) -Force | Out-Null
$stream=[System.IO.File]::Create($full)
$writer=[System.IO.BinaryWriter]::new($stream)
try{
 $writer.Write([uint16]0);$writer.Write([uint16]1);$writer.Write([uint16]$sizes.Count)
 $offset=6+16*$sizes.Count
 for($i=0;$i -lt $sizes.Count;$i++){
  $side=[byte]($sizes[$i] % 256)
  $writer.Write($side);$writer.Write($side)
  $writer.Write([byte]0);$writer.Write([byte]0)
  $writer.Write([uint16]1);$writer.Write([uint16]32)
  $writer.Write([uint32]$images[$i].Length);$writer.Write([uint32]$offset)
  $offset+=$images[$i].Length
 }
 foreach($png in $images){$writer.Write([byte[]]$png)}
}finally{$writer.Dispose()}
$icon=[System.Drawing.Icon]::new($full,256,256)
try{if($icon.Width -ne 256 -or $icon.Height -ne 256){throw 'Generated school icon is invalid'}}finally{$icon.Dispose()}
Write-Host "School crest generated at all seven Windows icon resolutions."
Get-FileHash $full -Algorithm SHA256
