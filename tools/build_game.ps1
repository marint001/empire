# Builds the game as a program: build\Empire\Empire.exe. Started by
# build_game.bat, so that somebody who only has this folder can play.
#
# It needs Godot 4.8 (the program that packs the game) and Godot's empty Windows
# program, which the game is put into. When they are not there, they are
# downloaded from Godot's official releases into build\tools, once. The empty
# program is one file in an archive of 1.3 GB: only that part is downloaded.
#
# For another version of Godot, change the four values below.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'  # its progress bar makes downloads slow
$Version = '4.8'
$Release = "https://github.com/godotengine/godot/releases/download/$Version-stable"
# Fingerprints (SHA-256) of the two files, so that nothing else is ever run.
$GodotHash = 'A7E86C1DCBF8A1846F5F26C3D35A2BDD222459B5FC74C52F13F4422941E38001'
$TemplateHash = '582330ED96D4981BC408E6DB5CF2C46033C5E46C43254F229A6AB1EE1711F9EB'

$Project = Split-Path $PSScriptRoot -Parent
$Tools = Join-Path $Project 'build\tools'
$Out = Join-Path $Project 'build\Empire'
$Template = Join-Path $Tools 'windows_release_x86_64.exe'

function Test-Godot([string]$path) {
	if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
	try { return "$(& $path --version)".StartsWith("$Version.stable.official") } catch { return $false }
}

function Find-Godot {
	$places = @($env:GODOT, "$Tools\Godot_v$Version-stable_win64_console.exe")
	$places += (Get-Command godot -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
	foreach ($folder in "$env:USERPROFILE\Downloads", "$env:USERPROFILE\Desktop") {
		$places += "$folder\Godot_v$Version-stable_win64_console.exe"
		$places += "$folder\Godot_v$Version-stable_win64.exe\Godot_v$Version-stable_win64_console.exe"
		$places += "$folder\Godot_v$Version-stable_win64\Godot_v$Version-stable_win64_console.exe"
	}
	foreach ($place in $places) { if (Test-Godot $place) { return $place } }
	return $null
}

function Test-Hash([string]$path, [string]$hash) {
	return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $hash
}

# A file on the internet of which only the parts that are read are downloaded.
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Net;

public class PartsOfDownload : Stream {
	const int Block = 8 * 1024 * 1024;
	readonly string url;
	long length, position, start;
	byte[] data = new byte[0];

	public PartsOfDownload(string url) {
		this.url = url;
		Fetch(0, 1);
	}

	void Fetch(long from, int count) {
		for (int attempt = 1; ; attempt++) {
			try {
				var request = (HttpWebRequest)WebRequest.Create(url);
				request.AddRange(from, from + count - 1);
				request.Timeout = request.ReadWriteTimeout = 60000;
				using (var answer = (HttpWebResponse)request.GetResponse()) {
					if (answer.StatusCode != HttpStatusCode.PartialContent)
						throw new IOException("the server does not send parts of a file");
					string range = answer.Headers["Content-Range"];
					length = long.Parse(range.Substring(range.IndexOf('/') + 1));
					using (var memory = new MemoryStream()) {
						answer.GetResponseStream().CopyTo(memory);
						data = memory.ToArray();
						start = from;
					}
				}
				if (data.Length != Math.Min(count, length - from)) throw new IOException("the connection was cut");
				return;
			} catch (Exception) {
				if (attempt == 4) throw;
				System.Threading.Thread.Sleep(1500 * attempt);
			}
		}
	}

	public override int Read(byte[] buffer, int offset, int count) {
		if (position >= length || count == 0) return 0;
		if (position < start || position >= start + data.Length)
			Fetch(position, (int)Math.Min(Block, length - position));
		int n = (int)Math.Min(count, start + data.Length - position);
		Array.Copy(data, position - start, buffer, offset, n);
		position += n;
		return n;
	}

	public override long Seek(long offset, SeekOrigin origin) {
		return position = origin == SeekOrigin.Begin ? offset : origin == SeekOrigin.Current ? position + offset : length + offset;
	}

	public override bool CanRead { get { return true; } }
	public override bool CanSeek { get { return true; } }
	public override bool CanWrite { get { return false; } }
	public override long Length { get { return length; } }
	public override long Position { get { return position; } set { position = value; } }
	public override void Flush() { }
	public override void SetLength(long value) { throw new NotSupportedException(); }
	public override void Write(byte[] buffer, int offset, int count) { throw new NotSupportedException(); }
}
'@

function Get-Godot {
	Write-Host "Downloading Godot $Version (70 MB)..."
	$zip = Join-Path $Tools 'godot.zip'
	Invoke-WebRequest "$Release/Godot_v$Version-stable_win64.exe.zip" -OutFile $zip -UseBasicParsing
	if (-not (Test-Hash $zip $GodotHash)) {
		Remove-Item -LiteralPath $zip
		throw 'The downloaded Godot is not the file it should be. Try again later.'
	}
	Expand-Archive -LiteralPath $zip -DestinationPath $Tools -Force
	Remove-Item -LiteralPath $zip
}

function Get-Template {
	Add-Type -AssemblyName System.IO.Compression
	$name = Split-Path $Template -Leaf
	$part = "$Template.part"
	$download = New-Object PartsOfDownload "$Release/Godot_v$Version-stable_export_templates.tpz"
	$archive = New-Object System.IO.Compression.ZipArchive $download
	$entry = $archive.GetEntry("templates/$name")
	if ($null -eq $entry) { throw "There is no $name in Godot's archive." }
	Write-Host ("Downloading Godot's Windows program ({0:N0} MB)..." -f ($entry.CompressedLength / 1MB))
	$from = $entry.Open()
	$to = [IO.File]::Create($part)
	try { $from.CopyTo($to) } finally { $to.Dispose(); $from.Dispose(); $archive.Dispose() }
	if (-not (Test-Hash $part $TemplateHash)) {
		Remove-Item -LiteralPath $part
		throw 'The downloaded Windows program is not the file it should be. Try again later.'
	}
	Move-Item -LiteralPath $part -Destination $Template -Force
}

try {
	if (-not [Environment]::Is64BitOperatingSystem) { throw 'The game needs a 64-bit Windows.' }
	[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
	New-Item -ItemType Directory -Force $Tools, $Out | Out-Null
	# Godot must not take what is in here for a part of the game.
	Set-Content -LiteralPath (Join-Path $Project 'build\.gdignore') -Value ''

	if (-not (Test-Path -LiteralPath "$Project\native\bin\empire_native.dll")) {
		throw 'native\bin\empire_native.dll is missing. Get the whole project again (git pull).'
	}
	$godot = Find-Godot
	if (-not $godot) {
		Get-Godot
		$godot = Find-Godot
		if (-not $godot) { throw 'Godot was downloaded but does not start.' }
	}
	Write-Host "Godot: $godot"
	if (-not (Test-Path -LiteralPath $Template)) { Get-Template }

	# An old program must not look like a new one if something goes wrong.
	$exe = Join-Path $Out 'Empire.exe'
	if (Test-Path -LiteralPath $exe) {
		try { Remove-Item -LiteralPath $exe -Force } catch { throw 'The game is still running. Close it first.' }
	}
	$log = Join-Path $Project 'build\build.log'
	Write-Host 'Building the game (about half a minute)...'
	# (Otherwise Windows PowerShell takes every warning of a program for an error.)
	$ErrorActionPreference = 'Continue'
	& $godot --headless --path $Project --import 2>&1 | Out-File -LiteralPath $log -Encoding utf8
	& $godot --headless --path $Project --export-release Windows $exe 2>&1 | Out-File -LiteralPath $log -Encoding utf8 -Append
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($code -ne 0 -or -not (Test-Path -LiteralPath $exe) -or -not (Test-Path -LiteralPath "$Out\empire_native.dll")) {
		Get-Content -LiteralPath $log -Tail 25 | Write-Host
		throw "Godot could not build the game (see $log)."
	}
	Write-Host ''
	Write-Host "Done: $exe" -ForegroundColor Green
	Write-Host 'The folder build\Empire is the whole game: zip it to give it to somebody else.'
	exit 0
} catch {
	Write-Host ''
	Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
	exit 1
}
