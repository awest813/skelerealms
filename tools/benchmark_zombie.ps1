param([ValidateRange(1,10)][int]$Repeats=3,[string]$Label='candidate')
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
$fingerprint=(Get-FrameworkFingerprint $repo).digest
$godot=(Resolve-Path (Join-Path $repo '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe')).Path
$relative='.local/benchmark_zombie/run-'+[Guid]::NewGuid().ToString('N')
$hostDir=Join-Path $repo $relative
& (Join-Path $PSScriptRoot 'prepare_example.ps1') -OutputPath $relative
Copy-Item -LiteralPath (Join-Path $repo 'tests/zombie_benchmark.gd') -Destination (Join-Path $hostDir 'capture_zombie_benchmark.gd')
$runs=[Collections.Generic.List[object]]::new()
function Invoke-BenchmarkEngine([string]$Step,[string[]]$EngineArgs){
 $info=[Diagnostics.ProcessStartInfo]::new($godot)
 $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
 $info.Environment['APPDATA']=Join-Path $hostDir 'userdata'
 foreach($argument in $EngineArgs){$info.ArgumentList.Add($argument)}
 $process=[Diagnostics.Process]::Start($info)
 try{
  $out=$process.StandardOutput.ReadToEndAsync();$err=$process.StandardError.ReadToEndAsync()
  $timeout=-not $process.WaitForExit(120000)
  if($timeout){$process.Kill($true);$process.WaitForExit()}
  $stdout=$out.GetAwaiter().GetResult();$stderr=$err.GetAwaiter().GetResult()
  [IO.File]::WriteAllText((Join-Path $hostDir "$Step.out"),$stdout);[IO.File]::WriteAllText((Join-Path $hostDir "$Step.err"),$stderr)
  if($timeout -or $process.ExitCode -ne 0 -or ($stdout+$stderr) -match 'SCRIPT ERROR:|ERROR:|ObjectDB instances leaked|resources still in use at exit'){throw "Benchmark failed: $Step. Inspect $hostDir"}
  if($Step -ne 'import' -and $stdout -notmatch 'ZOMBIE BENCHMARK: PASS'){throw 'Benchmark did not complete'}
 }finally{$process.Dispose()}
}
Invoke-BenchmarkEngine 'import' @('--headless','--path',$hostDir,'--editor','--import')
for($i=1;$i -le $Repeats;$i++){
 Invoke-BenchmarkEngine "run-$i" @('--headless','--path',$hostDir,'-s','res://capture_zombie_benchmark.gd')
 $runs.Add((Get-Content (Join-Path $hostDir 'benchmark.json') -Raw|ConvertFrom-Json))
 Write-Output "Benchmark $i passed"
}
if((Get-FrameworkFingerprint $repo).digest -ne $fingerprint){throw 'Source changed during measurement'}
$report=[ordered]@{sourceFingerprint=$fingerprint;label=$Label;completedUtc=[DateTime]::UtcNow.ToString('o');host=$hostDir;runs=$runs.ToArray()}
$path=Join-Path $hostDir 'report.json'
[IO.File]::WriteAllText($path,($report|ConvertTo-Json -Depth 10))
Write-Output $path
