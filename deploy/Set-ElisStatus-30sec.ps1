# Change ONLY the existing, reviewed status task to two offset 1-minute triggers.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$t = Get-ScheduledTask -TaskName 'ELIS Live Status - Refresh'
$a = (Get-Date).AddMinutes(1)
$a = $a.AddSeconds(-$a.Second).AddMilliseconds(-$a.Millisecond)
$tr1 = New-ScheduledTaskTrigger -Once -At $a -RepetitionInterval (New-TimeSpan -Minutes 1)
$tr2 = New-ScheduledTaskTrigger -Once -At $a.AddSeconds(30) -RepetitionInterval (New-TimeSpan -Minutes 1)
Set-ScheduledTask -TaskName $t.TaskName -Trigger @($tr1,$tr2) | Out-Null
(Get-ScheduledTask -TaskName $t.TaskName).Triggers | ForEach-Object { $_.StartBoundary; $_.Repetition.Interval }
Get-ScheduledTaskInfo -TaskName $t.TaskName | Format-List LastRunTime,LastTaskResult,NextRunTime
