$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Engine = Join-Path $Root 'engine\ox_video_engine.py'
$Tools = Join-Path $Root 'tools'
$ConfigDir = Join-Path $Root 'config'
$PythonFile = Join-Path $ConfigDir 'python_path.txt'
$UserConfigDir = Join-Path $env:APPDATA 'OXVideoMaker'
$UserSettings = Join-Path $UserConfigDir 'settings.json'
New-Item -ItemType Directory -Force -Path $UserConfigDir | Out-Null

function Show-Error([string]$Message) {
    [System.Windows.MessageBox]::Show($Message,'OX Video Maker',[System.Windows.MessageBoxButton]::OK,[System.Windows.MessageBoxImage]::Error) | Out-Null
}
function Show-Info([string]$Message) {
    [System.Windows.MessageBox]::Show($Message,'OX Video Maker',[System.Windows.MessageBoxButton]::OK,[System.Windows.MessageBoxImage]::Information) | Out-Null
}
function Format-Time([double]$Seconds) {
    if ($Seconds -lt 0) { $Seconds = 0 }
    $ts = [TimeSpan]::FromSeconds([math]::Round($Seconds))
    if ($ts.TotalHours -ge 1) { return ('{0}h {1:00}m {2:00}s' -f [math]::Floor($ts.TotalHours),$ts.Minutes,$ts.Seconds) }
    if ($ts.TotalMinutes -ge 1) { return ('{0}m {1:00}s' -f [math]::Floor($ts.TotalMinutes),$ts.Seconds) }
    return ('{0}s' -f $ts.Seconds)
}
function Parse-Time([string]$Text) {
    $t=$Text.Trim()
    if ($t -match '^\d+(\.\d+)?$') { return [double]$t }
    $p=$t.Split(':')
    if ($p.Count -eq 2 -and $p[0] -match '^\d+$' -and $p[1] -match '^\d+$') {
        $m=[int]$p[0]; $s=[int]$p[1]; if($s -ge 60){throw 'Seconds must be below 60.'}; return ($m*60+$s)
    }
    if ($p.Count -eq 3 -and $p[0] -match '^\d+$' -and $p[1] -match '^\d+$' -and $p[2] -match '^\d+$') {
        $h=[int]$p[0]; $m=[int]$p[1]; $s=[int]$p[2]; if($m -ge 60 -or $s -ge 60){throw 'Minutes and seconds must be below 60.'}; return ($h*3600+$m*60+$s)
    }
    throw 'Use MM:SS or HH:MM:SS.'
}
function Natural-Key([string]$Name) {
    $parts=[regex]::Split($Name,'(\d+)')
    $out=foreach($part in $parts){ if($part -match '^\d+$'){ $part.PadLeft(20,'0') } else { $part.ToLowerInvariant() } }
    return ($out -join '|')
}
function Get-FFprobePath {
    $local=Join-Path $Tools 'ffprobe.exe'; if(Test-Path $local){ return $local }
    $cmd=Get-Command ffprobe.exe -ErrorAction SilentlyContinue; if($cmd){ return $cmd.Source }
    throw 'FFprobe is missing. Close the app and run OX Video Maker.bat again to repair dependencies.'
}
function Get-Duration([string]$Path) {
    $ffprobe=Get-FFprobePath
    $psi=New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName=$ffprobe
    $psi.Arguments='-v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "'+($Path.Replace('"','\"'))+'"'
    $psi.UseShellExecute=$false; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true; $psi.CreateNoWindow=$true
    $p=New-Object System.Diagnostics.Process; $p.StartInfo=$psi; [void]$p.Start(); $text=$p.StandardOutput.ReadToEnd(); $err=$p.StandardError.ReadToEnd(); $p.WaitForExit()
    if($p.ExitCode -ne 0){ throw "Could not read duration: $([IO.Path]::GetFileName($Path))`n$err" }
    try { return [double]::Parse($text.Trim(),[Globalization.CultureInfo]::InvariantCulture) } catch { throw "Could not read duration: $([IO.Path]::GetFileName($Path))" }
}
function Find-Python {
    if(Test-Path $PythonFile){ $p=(Get-Content $PythonFile -Raw).Trim(); if(Test-Path $p){ return $p } }
    foreach($candidate in @(
        "$env:LOCALAPPDATA\Programs\Python\Python313\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python314\python.exe",
        "$env:ProgramFiles\Python313\python.exe",
        "$env:ProgramFiles\Python314\python.exe"
    )) { if(Test-Path $candidate){ return $candidate } }
    $cmd=Get-Command python.exe -ErrorAction SilentlyContinue; if($cmd -and $cmd.Source -notlike '*WindowsApps*'){ return $cmd.Source }
    return $null
}
function Save-Settings {
    try {
        $obj=[ordered]@{ settings_version=2; use_promo=[bool]$UsePromo.IsChecked; remember_promo=[bool]$RememberPromo.IsChecked; promo=if($RememberPromo.IsChecked){$PromoPath.Text}else{''}; insert_mode=$InsertMode.SelectedIndex; custom_time=$CustomTime.Text; quality=if($Quality.SelectedIndex -eq 1){'720p'}else{'1080p'} }
        $obj | ConvertTo-Json | Set-Content -Encoding UTF8 $UserSettings
    } catch {}
}
function Load-Settings {
    if(Test-Path $UserSettings){
        try {
            $s=Get-Content $UserSettings -Raw | ConvertFrom-Json
            $RememberPromo.IsChecked=[bool]$s.remember_promo
            if($null -ne $s.use_promo){$UsePromo.IsChecked=[bool]$s.use_promo}else{$UsePromo.IsChecked=$true}
            if($s.remember_promo -and $s.promo -and (Test-Path $s.promo)){ $PromoPath.Text=$s.promo }
            $settingsVersion=if($null -ne $s.settings_version){[int]$s.settings_version}else{0}
            if($settingsVersion -lt 2){
                # One-time migration: new default is After first episode + 00:00:00.
                $InsertMode.SelectedIndex=0
                $CustomTime.Text='00:00:00'
            } else {
                if($null -ne $s.insert_mode){ $InsertMode.SelectedIndex=[int]$s.insert_mode }else{$InsertMode.SelectedIndex=0}
                if($s.custom_time){ $CustomTime.Text=$s.custom_time }else{$CustomTime.Text='00:00:00'}
            }
            if($s.quality -eq '720p'){$Quality.SelectedIndex=1}else{$Quality.SelectedIndex=0}
        } catch {}
    }
}

[xml]$Xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="OX Video Maker" Width="940" Height="790" MinWidth="820" MinHeight="700" WindowStartupLocation="CenterScreen" Background="#F4F6F8" FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="Button"><Setter Property="Padding" Value="14,8"/><Setter Property="Margin" Value="4"/><Setter Property="FontSize" Value="14"/><Setter Property="Cursor" Value="Hand"/></Style>
    <Style TargetType="TextBox"><Setter Property="Padding" Value="8,6"/><Setter Property="Margin" Value="4"/><Setter Property="FontSize" Value="14"/></Style>
    <Style TargetType="ComboBox"><Setter Property="Padding" Value="8,6"/><Setter Property="Margin" Value="4"/><Setter Property="FontSize" Value="14"/></Style>
    <Style TargetType="GroupBox"><Setter Property="Margin" Value="0,0,0,12"/><Setter Property="Padding" Value="10"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/></Style>
  </Window.Resources>
  <Grid Margin="22">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="0,0,0,16">
      <TextBlock Text="OX VIDEO MAKER" FontSize="28" FontWeight="Bold" Foreground="#101828"/>
      <TextBlock Text="Poster story video + smooth promo insertion" FontSize="14" Foreground="#667085" Margin="0,3,0,0"/>
    </StackPanel>
    <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
      <StackPanel>
        <GroupBox Header="1. Video name">
          <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBox x:Name="VideoName" Grid.Column="0" Text="" ToolTip="Type the final MP4 name now. You can still choose the save folder after creation."/>
            <TextBlock Grid.Column="1" Text=".mp4" VerticalAlignment="Center" Margin="8,0,6,0" Foreground="#667085" FontWeight="Normal"/>
          </Grid>
        </GroupBox>
        <GroupBox Header="2. Promo video (optional)">
          <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions><Grid.RowDefinitions><RowDefinition/><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
            <CheckBox x:Name="UsePromo" Grid.Row="0" Grid.ColumnSpan="2" Content="Include promo video" IsChecked="True" Margin="7,4,0,8" FontWeight="SemiBold"/>
            <TextBox x:Name="PromoPath" Grid.Row="1" Grid.Column="0" IsReadOnly="True"/>
            <Button x:Name="BrowsePromo" Grid.Row="1" Grid.Column="1" Content="Select Promo"/>
            <CheckBox x:Name="RememberPromo" Grid.Row="2" Grid.Column="0" Content="Remember this promo for next time" Margin="7,7,0,2" FontWeight="Normal"/>
          </Grid>
        </GroupBox>
        <GroupBox Header="3. Poster">
          <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBox x:Name="PosterPath" Grid.Column="0" IsReadOnly="True"/>
            <Button x:Name="BrowsePoster" Grid.Column="1" Content="Select Poster"/>
          </Grid>
        </GroupBox>
        <GroupBox Header="4. Story audio files">
          <Grid><Grid.RowDefinitions><RowDefinition Height="190"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <ListBox x:Name="AudioList" Grid.Row="0" Margin="4" FontSize="14" SelectionMode="Single"/>
            <WrapPanel Grid.Row="1" HorizontalAlignment="Left">
              <Button x:Name="AddAudio" Content="Add Audio Files"/><Button x:Name="MoveUp" Content="Up"/><Button x:Name="MoveDown" Content="Down"/><Button x:Name="RemoveAudio" Content="Remove"/><Button x:Name="ClearAudio" Content="Clear"/>
            </WrapPanel>
          </Grid>
        </GroupBox>
        <GroupBox Header="5. Where should the promo play?">
          <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="220"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
            <ComboBox x:Name="InsertMode" Grid.Row="0" Grid.Column="0" SelectedIndex="0">
              <ComboBoxItem Content="After first episode" Tag="after-first"/><ComboBoxItem Content="After selected episode" Tag="after-episode"/><ComboBoxItem Content="Custom time" Tag="custom"/>
            </ComboBox>
            <ComboBox x:Name="EpisodeChoice" Grid.Row="0" Grid.Column="1" IsEnabled="False"/>
            <TextBlock Grid.Row="1" Grid.Column="0" Text="Custom time:" VerticalAlignment="Center" Margin="7,5" FontWeight="Normal"/>
            <TextBox x:Name="CustomTime" Grid.Row="1" Grid.Column="1" Text="00:00:00" IsEnabled="False" ToolTip="Examples: 00:00:00, 04:00, 12:30, 01:05:20"/>
          </Grid>
        </GroupBox>
        <GroupBox Header="6. Output quality">
          <ComboBox x:Name="Quality" SelectedIndex="0">
            <ComboBoxItem Content="1080p High Quality (recommended)" Tag="1080p"/>
            <ComboBoxItem Content="720p Efficient (smaller/faster)" Tag="720p"/>
          </ComboBox>
        </GroupBox>
        <GroupBox Header="Video information">
          <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0"><TextBlock Text="Story duration" Foreground="#667085" FontWeight="Normal"/><TextBlock x:Name="StoryDuration" Text="-" FontSize="17" FontWeight="SemiBold"/></StackPanel>
            <StackPanel Grid.Column="1"><TextBlock Text="Promo position" Foreground="#667085" FontWeight="Normal"/><TextBlock x:Name="InsertPosition" Text="-" FontSize="17" FontWeight="SemiBold"/></StackPanel>
            <StackPanel Grid.Column="2"><TextBlock Text="Final duration" Foreground="#667085" FontWeight="Normal"/><TextBlock x:Name="FinalDuration" Text="-" FontSize="17" FontWeight="SemiBold"/></StackPanel>
          </Grid>
        </GroupBox>
        <GroupBox Header="Processing">
          <StackPanel>
            <TextBlock x:Name="StatusText" Text="Select your files, then click Create Video." FontWeight="Normal" FontSize="15" Margin="4"/>
            <ProgressBar x:Name="Progress" Height="20" Minimum="0" Maximum="100" Value="0" Margin="4,8"/>
            <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock x:Name="ProgressText" Grid.Column="0" Text="0%" Margin="4" FontWeight="Normal"/>
              <TextBlock x:Name="EstimateText" Grid.Column="1" Text="Estimated time: shown after Start" Margin="4" FontWeight="Normal"/>
              <TextBlock x:Name="RemainingText" Grid.Column="2" Text="Remaining: -" Margin="4" FontWeight="Normal"/>
            </Grid>
            <TextBox x:Name="LogBox" Height="100" Margin="4,8,4,4" IsReadOnly="True" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap" FontFamily="Consolas" FontSize="11" Visibility="Collapsed"/>
            <CheckBox x:Name="ShowLog" Content="Show technical details" Margin="7,4" FontWeight="Normal"/>
          </StackPanel>
        </GroupBox>
      </StackPanel>
    </ScrollViewer>
    <Grid Grid.Row="2" Margin="0,14,0,0"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <TextBlock x:Name="ReadyText" Grid.Column="0" Text="Ready" VerticalAlignment="Center" Foreground="#667085"/>
      <Button x:Name="SaveVideo" Grid.Column="1" Content="Save Video" IsEnabled="False"/>
      <Button x:Name="NewVideo" Grid.Column="2" Content="MAKE ANOTHER VIDEO" IsEnabled="False"/>
      <Button x:Name="CancelButton" Grid.Column="3" Content="Cancel" IsEnabled="False"/>
      <Button x:Name="CreateButton" Grid.Column="4" Content="CREATE VIDEO" Background="#12B76A" Foreground="White" FontWeight="Bold" Padding="22,10"/>
    </Grid>
  </Grid>
</Window>
'@
$reader=New-Object System.Xml.XmlNodeReader $Xaml
$Window=[Windows.Markup.XamlReader]::Load($reader)
$names=@('VideoName','UsePromo','PromoPath','BrowsePromo','RememberPromo','PosterPath','BrowsePoster','AudioList','AddAudio','MoveUp','MoveDown','RemoveAudio','ClearAudio','InsertMode','EpisodeChoice','CustomTime','Quality','StoryDuration','InsertPosition','FinalDuration','StatusText','Progress','ProgressText','EstimateText','RemainingText','LogBox','ShowLog','ReadyText','SaveVideo','NewVideo','CancelButton','CreateButton')
foreach($n in $names){ Set-Variable -Name $n -Value $Window.FindName($n) -Scope Script }

$script:AudioDurations=@{}
$script:PromoDuration=0.0
$script:CurrentProcess=$null
$script:CurrentStage=0
$script:StageTotal=6
$script:EstimatedSeconds=$null
$script:StartTime=$null
$script:TempOutput=$null
$script:CompletedOutput=$null
$script:WorkRoot=$null
$script:OutTask=$null
$script:ErrTask=$null

function Get-AudioPaths { $arr=@(); foreach($item in $AudioList.Items){ $arr += [string]$item.Tag }; return $arr }
function Update-EpisodeChoices {
    $selected=$EpisodeChoice.SelectedIndex
    $EpisodeChoice.Items.Clear()
    $paths=Get-AudioPaths
    if($paths.Count -gt 0){
        for($i=0;$i -lt $paths.Count;$i++){
            $ci=New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content="After episode $($i+1): $([IO.Path]::GetFileNameWithoutExtension($paths[$i]))"
            $ci.Tag=$i+1
            [void]$EpisodeChoice.Items.Add($ci)
        }
        if($EpisodeChoice.Items.Count -gt 0){ $EpisodeChoice.SelectedIndex=[math]::Min([math]::Max($selected,0),$EpisodeChoice.Items.Count-1) }
    }
}
function Update-Info {
    try {
        $paths=Get-AudioPaths
        $story=0.0
        foreach($p in $paths){
            if(-not $script:AudioDurations.ContainsKey($p)){ $script:AudioDurations[$p]=Get-Duration $p }
            $story += [double]$script:AudioDurations[$p]
        }
        $promoEnabledLocal=[bool]$UsePromo.IsChecked
        if($promoEnabledLocal -and $PromoPath.Text -and (Test-Path $PromoPath.Text)){ $script:PromoDuration=Get-Duration $PromoPath.Text } else { $script:PromoDuration=0.0 }
        $StoryDuration.Text=if($story -gt 0){Format-Time $story}else{'-'}
        $insert=$null
        $mode=(($InsertMode.SelectedItem).Tag)
        if($promoEnabledLocal -and $story -gt 0){
            if($mode -eq 'after-first' -and $paths.Count -gt 0){ $insert=[double]$script:AudioDurations[$paths[0]] }
            elseif($mode -eq 'after-episode' -and $EpisodeChoice.SelectedItem){
                $count=[int]$EpisodeChoice.SelectedItem.Tag; $insert=0.0; for($i=0;$i -lt $count;$i++){ $insert += [double]$script:AudioDurations[$paths[$i]] }
            }
            elseif($mode -eq 'custom'){ try{$insert=Parse-Time $CustomTime.Text}catch{$insert=$null} }
        }
        $InsertPosition.Text=if(-not $promoEnabledLocal){'No promo'}elseif($null -ne $insert){Format-Time $insert}else{'-'}
        $FinalDuration.Text=if($story -gt 0){Format-Time ($story+$script:PromoDuration)}else{'-'}
    } catch { $ReadyText.Text=$_.Exception.Message }
}
function Set-Running([bool]$Running){
    $enabled=-not $Running
    if($null -ne $UsePromo){$UsePromo.IsEnabled=$enabled}
    if($null -ne $VideoName){$VideoName.IsEnabled=$enabled}
    if($null -ne $BrowsePoster){$BrowsePoster.IsEnabled=$enabled}
    if($null -ne $AddAudio){$AddAudio.IsEnabled=$enabled}
    if($null -ne $MoveUp){$MoveUp.IsEnabled=$enabled}
    if($null -ne $MoveDown){$MoveDown.IsEnabled=$enabled}
    if($null -ne $RemoveAudio){$RemoveAudio.IsEnabled=$enabled}
    if($null -ne $ClearAudio){$ClearAudio.IsEnabled=$enabled}
    if($null -ne $Quality){$Quality.IsEnabled=$enabled}
    if(-not $Running){
        Update-ModeControls
    } else {
        if($null -ne $BrowsePromo){$BrowsePromo.IsEnabled=$false}
        if($null -ne $RememberPromo){$RememberPromo.IsEnabled=$false}
        if($null -ne $InsertMode){$InsertMode.IsEnabled=$false}
        if($null -ne $EpisodeChoice){$EpisodeChoice.IsEnabled=$false}
        if($null -ne $CustomTime){$CustomTime.IsEnabled=$false}
    }
    if($null -ne $CreateButton){$CreateButton.IsEnabled=$enabled}
    if($null -ne $CancelButton){$CancelButton.IsEnabled=$Running}
}
function Update-ModeControls {
    if($null -eq $InsertMode -or $null -eq $UsePromo){ return }
    $selected=$InsertMode.SelectedItem
    $mode=if($null -ne $selected){[string]$selected.Tag}else{'after-first'}
    $enabled=[bool]$UsePromo.IsChecked -and $null -eq $script:CurrentProcess
    if($null -ne $BrowsePromo){$BrowsePromo.IsEnabled=$enabled}
    if($null -ne $RememberPromo){$RememberPromo.IsEnabled=$enabled}
    $InsertMode.IsEnabled=$enabled
    if($null -ne $EpisodeChoice){$EpisodeChoice.IsEnabled=($enabled -and $mode -eq 'after-episode' -and $AudioList.Items.Count -gt 0)}
    if($null -ne $CustomTime){$CustomTime.IsEnabled=($enabled -and $mode -eq 'custom')}
}
function Reset-ForNextVideo {
    if($script:CurrentProcess -and -not $script:CurrentProcess.HasExited){ return }
    # The promo and insertion preference intentionally stay selected for fast repeat work.
    $VideoName.Text=''
    $PosterPath.Text=''
    $AudioList.Items.Clear()
    $script:AudioDurations=@{}
    $script:PromoDuration=if($UsePromo.IsChecked -and $PromoPath.Text -and (Test-Path $PromoPath.Text)){Get-Duration $PromoPath.Text}else{0.0}
    $script:CompletedOutput=$null
    $script:CompletedVideoName=$null
    $script:TempOutput=$null
    $script:EstimatedSeconds=$null
    $script:StartTime=$null
    $script:CurrentStage=0
    $Progress.Value=0
    $ProgressText.Text='0%'
    $EstimateText.Text='Estimated creation time: -'
    $RemainingText.Text='Remaining: -'
    $StatusText.Text='Select a new poster and audio files, then click Create Video.'
    $ReadyText.Text='Ready for the next video. Promo and insertion setting kept.'
    $LogBox.Clear()
    $SaveVideo.IsEnabled=$false
    $NewVideo.IsEnabled=$false
    Update-EpisodeChoices
    Update-ModeControls
    Update-Info
    try {
        if($script:WorkRoot -and (Test-Path $script:WorkRoot)){ Remove-Item -LiteralPath $script:WorkRoot -Recurse -Force -ErrorAction SilentlyContinue }
    } catch {}
    $script:WorkRoot=$null
    [void]$BrowsePoster.Focus()
}

function Prompt-Save {
    if(-not $script:CompletedOutput -or -not (Test-Path $script:CompletedOutput)){ return }
    $dlg=New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title='Save your finished video'; $dlg.Filter='MP4 Video (*.mp4)|*.mp4'; $dlg.DefaultExt='.mp4'; $dlg.AddExtension=$true
    $requestedName=if($script:CompletedVideoName){[string]$script:CompletedVideoName}else{[string]$VideoName.Text}
    if([string]::IsNullOrWhiteSpace($requestedName)){
        $requestedName=if($PosterPath.Text){[IO.Path]::GetFileNameWithoutExtension($PosterPath.Text)}else{'FINAL_VIDEO'}
    }
    $requestedName=[IO.Path]::GetFileNameWithoutExtension($requestedName.Trim())
    $safeName=(($requestedName -replace '[\\/:*?"<>|]','_').Trim())
    if([string]::IsNullOrWhiteSpace($safeName)){$safeName='FINAL_VIDEO'}
    $dlg.FileName=$safeName+'.mp4'
    if($dlg.ShowDialog($Window) -eq $true){
        try {
            Copy-Item -Force $script:CompletedOutput $dlg.FileName
            $ReadyText.Text="Saved: $($dlg.FileName)"
            $NewVideo.IsEnabled=$true
            Show-Info "Video saved successfully.`n`n$($dlg.FileName)`n`nClick MAKE ANOTHER VIDEO to start the next one without clearing everything manually."
        }
        catch { Show-Error $_.Exception.Message }
    }
}

$BrowsePromo.Add_Click({
    $d=New-Object Microsoft.Win32.OpenFileDialog; $d.Title='Select promo video'; $d.Filter='Video files|*.mp4;*.mov;*.mkv;*.webm;*.m4v|All files|*.*'
    if($d.ShowDialog($Window) -eq $true){ $PromoPath.Text=$d.FileName; Update-Info; Save-Settings }
})
$BrowsePoster.Add_Click({
    $d=New-Object Microsoft.Win32.OpenFileDialog; $d.Title='Select poster image'; $d.Filter='Images|*.png;*.jpg;*.jpeg;*.webp;*.bmp|All files|*.*'
    if($d.ShowDialog($Window) -eq $true){ $PosterPath.Text=$d.FileName; if([string]::IsNullOrWhiteSpace($VideoName.Text)){ $VideoName.Text=[IO.Path]::GetFileNameWithoutExtension($d.FileName) }; Update-Info }
})
$AddAudio.Add_Click({
    $d=New-Object Microsoft.Win32.OpenFileDialog; $d.Title='Select story audio files'; $d.Multiselect=$true; $d.Filter='Audio files|*.mp3;*.wav;*.m4a;*.aac;*.flac;*.ogg;*.opus;*.wma;*.m4b|All files|*.*'
    if($d.ShowDialog($Window) -eq $true){
        $existing=@{}; foreach($x in $AudioList.Items){$existing[[string]$x.Tag]=$true}
        $files=$d.FileNames | Sort-Object { Natural-Key ([IO.Path]::GetFileName($_)) }
        foreach($f in $files){ if(-not $existing.ContainsKey($f)){ $li=New-Object System.Windows.Controls.ListBoxItem; $li.Content=[IO.Path]::GetFileName($f); $li.Tag=$f; [void]$AudioList.Items.Add($li); $existing[$f]=$true } }
        Update-EpisodeChoices; Update-ModeControls; Update-Info
    }
})
$MoveUp.Add_Click({$i=$AudioList.SelectedIndex;if($i -gt 0){$x=$AudioList.Items[$i];$AudioList.Items.RemoveAt($i);$AudioList.Items.Insert($i-1,$x);$AudioList.SelectedIndex=$i-1;Update-EpisodeChoices;Update-Info}})
$MoveDown.Add_Click({$i=$AudioList.SelectedIndex;if($i -ge 0 -and $i -lt $AudioList.Items.Count-1){$x=$AudioList.Items[$i];$AudioList.Items.RemoveAt($i);$AudioList.Items.Insert($i+1,$x);$AudioList.SelectedIndex=$i+1;Update-EpisodeChoices;Update-Info}})
$RemoveAudio.Add_Click({$i=$AudioList.SelectedIndex;if($i -ge 0){$AudioList.Items.RemoveAt($i);Update-EpisodeChoices;Update-ModeControls;Update-Info}})
$ClearAudio.Add_Click({$AudioList.Items.Clear();$script:AudioDurations=@{};Update-EpisodeChoices;Update-ModeControls;Update-Info})
$InsertMode.Add_SelectionChanged({Update-ModeControls;Update-Info;Save-Settings})
$EpisodeChoice.Add_SelectionChanged({Update-Info})
$CustomTime.Add_TextChanged({if($CustomTime.IsEnabled){Update-Info};Save-Settings})
$RememberPromo.Add_Click({Save-Settings})
$UsePromo.Add_Click({Update-ModeControls;Update-Info;Save-Settings})
$Quality.Add_SelectionChanged({Update-Info;Save-Settings})
$ShowLog.Add_Click({$LogBox.Visibility=if($ShowLog.IsChecked){'Visible'}else{'Collapsed'}})
$SaveVideo.Add_Click({Prompt-Save})
$NewVideo.Add_Click({Reset-ForNextVideo})

function Handle-EngineLine([string]$line) {
    if([string]::IsNullOrWhiteSpace($line)){ return }
    $LogBox.AppendText($line+"`r`n"); $LogBox.ScrollToEnd()
    if($line -notlike '@OXEVENT *'){ return }
    try {
        $ev=($line.Substring(9)|ConvertFrom-Json)
        switch($ev.event){
            'status' {$StatusText.Text=[string]$ev.message}
            'estimate' {$script:EstimatedSeconds=[double]$ev.estimated_seconds;$EstimateText.Text='Estimated creation time: '+(Format-Time $script:EstimatedSeconds);$FinalDuration.Text=Format-Time ([double]$ev.final_duration_seconds)}
            'stage' {$script:CurrentStage=[int]$ev.index;$script:StageTotal=[int]$ev.total;$StatusText.Text="Step $($ev.index) of $($ev.total): $($ev.name)"}
            'progress' {
                $sp=[double]$ev.percent
                $overall=(($script:CurrentStage-1)+($sp/100.0))/$script:StageTotal*100
                $overall=[math]::Min(99,[math]::Max(0,$overall))
                $Progress.Value=$overall
                $ProgressText.Text=('{0:0}% overall - {1:0}% current step' -f $overall,$sp)
            }
            'complete' {$script:CompletedOutput=[string]$ev.output;$Progress.Value=100;$ProgressText.Text='100%';$StatusText.Text='Video completed';$RemainingText.Text='Remaining: 0s';$SaveVideo.IsEnabled=$true}
        }
    } catch {}
}

$CreateButton.Add_Click({
    try {
        $promoEnabledValue=[bool]$UsePromo.IsChecked
        if($promoEnabledValue -and -not (Test-Path $PromoPath.Text)){throw 'Please select your promo video, or turn off Include promo video.'}
        if(-not (Test-Path $PosterPath.Text)){throw 'Please select your poster image.'}
        if([string]::IsNullOrWhiteSpace($VideoName.Text)){ $VideoName.Text=[IO.Path]::GetFileNameWithoutExtension($PosterPath.Text) }
        $script:CompletedVideoName=$VideoName.Text.Trim()
        $paths=Get-AudioPaths; if($paths.Count -lt 1){throw 'Please add at least one story audio file.'}
        $python=Find-Python; if(-not $python){throw 'Python is missing. Close the app and run OX Video Maker.bat to repair dependencies.'}
        $mode=(($InsertMode.SelectedItem).Tag)
        if($promoEnabledValue -and $mode -eq 'custom'){ $custom=[double](Parse-Time $CustomTime.Text); $story=0.0; foreach($ap in $paths){if(-not $script:AudioDurations.ContainsKey($ap)){$script:AudioDurations[$ap]=Get-Duration $ap};$story += [double]$script:AudioDurations[$ap]}; if($custom -lt 0 -or $custom -gt $story){throw 'Custom promo time must be between 00:00:00 and the story end.'} }
        Save-Settings
        $script:WorkRoot=Join-Path $env:TEMP ('OXVideoMaker_'+[guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $script:WorkRoot | Out-Null
        $script:TempOutput=Join-Path $script:WorkRoot 'completed_video.mp4'; $cfg=Join-Path $script:WorkRoot 'job.json'
        $afterEp=if($EpisodeChoice.SelectedItem){[int]$EpisodeChoice.SelectedItem.Tag}else{1}
        $outputQualityCode=if($Quality.SelectedIndex -eq 1){'720p'}else{'1080p'}
        $job=[ordered]@{poster=$PosterPath.Text;promo=if($promoEnabledValue){$PromoPath.Text}else{$null};audio=$paths;insert_mode=$mode;insert_at=$CustomTime.Text;after_episode=$afterEp;preserve_order=$true;quality=$outputQualityCode;output=$script:TempOutput}
        $jobJson=$job | ConvertTo-Json -Depth 4
        [System.IO.File]::WriteAllText($cfg,$jobJson,(New-Object System.Text.UTF8Encoding($false)))
        $script:CurrentStage=0; $script:EstimatedSeconds=$null; $script:StartTime=Get-Date; $script:CompletedOutput=$null
        $Progress.Value=0;$ProgressText.Text='0%';$EstimateText.Text='Estimating creation time...';$RemainingText.Text='Remaining: calculating...';$StatusText.Text='Analyzing files...';$LogBox.Clear();$SaveVideo.IsEnabled=$false;$NewVideo.IsEnabled=$false;Set-Running $true
        $psi=New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName=$python
        $psi.Arguments='"'+$Engine+'" --config "'+$cfg+'"'
        $psi.WorkingDirectory=$Root
        $psi.UseShellExecute=$false
        $psi.RedirectStandardOutput=$true
        $psi.RedirectStandardError=$true
        $psi.CreateNoWindow=$true
        $psi.EnvironmentVariables['PATH']=$Tools+';'+$env:PATH
        $p=New-Object System.Diagnostics.Process; $p.StartInfo=$psi; [void]$p.Start()
        $script:CurrentProcess=$p
        $script:OutTask=$p.StandardOutput.ReadLineAsync()
        $script:ErrTask=$p.StandardError.ReadLineAsync()
        $ReadyText.Text='Processing started.'
    } catch { Show-Error $_.Exception.Message }
})
$CancelButton.Add_Click({
    if($script:CurrentProcess -and -not $script:CurrentProcess.HasExited){
        $res=[System.Windows.MessageBox]::Show('Cancel the current video creation?','OX Video Maker',[System.Windows.MessageBoxButton]::YesNo,[System.Windows.MessageBoxImage]::Question)
        if($res -eq 'Yes'){ try{Start-Process taskkill.exe -ArgumentList @('/PID',$script:CurrentProcess.Id,'/T','/F') -WindowStyle Hidden -Wait}catch{}; $StatusText.Text='Cancelled.';$ReadyText.Text='Cancelled';Set-Running $false }
    }
})

$Timer=New-Object System.Windows.Threading.DispatcherTimer
$Timer.Interval=[TimeSpan]::FromMilliseconds(350)
$Timer.Add_Tick({
    if($script:OutTask -and $script:OutTask.IsCompleted){
        try { $line=$script:OutTask.Result; if($null -ne $line){Handle-EngineLine $line; if($script:CurrentProcess){$script:OutTask=$script:CurrentProcess.StandardOutput.ReadLineAsync()}} else {$script:OutTask=$null} } catch {$script:OutTask=$null}
    }
    if($script:ErrTask -and $script:ErrTask.IsCompleted){
        try { $line=$script:ErrTask.Result; if($null -ne $line){Handle-EngineLine $line; if($script:CurrentProcess){$script:ErrTask=$script:CurrentProcess.StandardError.ReadLineAsync()}} else {$script:ErrTask=$null} } catch {$script:ErrTask=$null}
    }
    if($script:StartTime){
        $elapsed=((Get-Date)-$script:StartTime).TotalSeconds
        if($script:EstimatedSeconds){ $remain=[math]::Max(0,$script:EstimatedSeconds-$elapsed); if($remain -gt 0){$RemainingText.Text='Approx. remaining: '+(Format-Time $remain)} elseif($script:CurrentProcess -and -not $script:CurrentProcess.HasExited){$RemainingText.Text='Approx. remaining: finalizing...'} }
    }
    if($script:CurrentProcess -and $script:CurrentProcess.HasExited){
        $exit=$script:CurrentProcess.ExitCode;$script:CurrentProcess=$null;Set-Running $false
        if($exit -eq 0 -and -not $script:CompletedOutput -and $script:TempOutput -and (Test-Path $script:TempOutput)){$script:CompletedOutput=$script:TempOutput}
        if($exit -eq 0 -and $script:CompletedOutput -and (Test-Path $script:CompletedOutput)){$Progress.Value=100;$ProgressText.Text='100%';$StatusText.Text='Video completed';$RemainingText.Text='Remaining: 0s';$SaveVideo.IsEnabled=$true;$ReadyText.Text='Completed - choose where to save it.';Prompt-Save}
        elseif($exit -ne 0){$ReadyText.Text='Video creation failed.';Show-Error "Video creation failed. Open 'Show technical details' to see the error."}
        elseif($exit -eq 0){$ReadyText.Text='Video finished but output file was not found.';Show-Error 'Processing ended, but the output MP4 could not be found.'}
    }
})
$Timer.Start()
$Window.Add_Closing({if($script:CurrentProcess -and -not $script:CurrentProcess.HasExited){$_.Cancel=$true;Show-Info 'Please cancel the current video creation before closing the app.'}else{Save-Settings}})
Load-Settings
Save-Settings
Update-EpisodeChoices;Update-ModeControls;Update-Info
[void]$Window.ShowDialog()
