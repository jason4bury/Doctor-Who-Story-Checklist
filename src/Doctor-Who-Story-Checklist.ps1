<#
.SYNOPSIS
    Doctor Who Story Checklist - Tick off the Doctor Who stories you own, from the First Doctor to the Eleventh, and K9 and Company.

.DESCRIPTION
    PowerShell/WPF tool for ticking off the Doctor Who stories you own.

    Every television story comes built in (assets\stories.json, with the DVD and Blu-ray box sets in assets\sets.json): the classic serials from 1963 to 1989,
    the 1996 TV film, the modern episodes and specials up to the Eleventh Doctor, and the spin-off
    K9 and Company, in broadcast order, with each Doctor, the season or series,
    when it was first shown, how many parts and who wrote it. The classic stories with episodes missing
    from the BBC archive say how many, and whether an animated version was made.

    For each story you tick whether you own it, what on (VHS, DVD, Blu-ray, Digital or Audio) and keep
    notes. Add story puts in anything that isn't on the list.

    Project layout (house style):
        <project>\Source\               the git repo (this script is in Source\src\)
        <project>\Source\assets\        icon (.ico), logo (.png) and the story list (stories.json)
        <project>\Builds\               "Doctor Who Story Checklist v<version>\" release folders, their zips and
                                        "Doctor Who Story Checklist.lnk", made by Build.cmd (no exe)
    Settings and data: %APPDATA%\Doctor Who Story Checklist

.NOTES
    Author:    Jason Rhodes
    Copyright: (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
    Story list: facts from Wikipedia's Doctor Who episode lists (CC BY-SA 4.0); see README.
    Version:   see $script:AppVersion below and CHANGELOG.md
    Runs in Windows PowerShell 5.1 on an STA thread (WPF needs it).
#>

#Requires -Version 5.1

$ErrorActionPreference = 'Stop'

# The version lives here and in CHANGELOG.md; Build.cmd stops if they disagree.
# Two-digit minor: 1.00, 1.01 ... 1.10. The release folder is "Doctor Who Story Checklist v<version>".
$script:AppName     = 'Doctor Who Story Checklist'
$script:AppVersion  = '1.03'
$script:Description = 'PowerShell/WPF tool for ticking off the Doctor Who stories you own'
$script:Copyright   = 'Copyright (c) 2026 Jason Rhodes'
$script:RepoUrl     = 'https://github.com/jason4bury/Doctor-Who-Story-Checklist'
$script:IsPrivate   = $false   # private tools keep their data in <project>\Data, inside the vault
$script:AppId       = 'jason4bury.Doctor-Who-Story-Checklist'   # taskbar ID; the shortcut made by New-DoctorWhoStoryChecklistShortcut.ps1 uses the same one

# ---------------------------------------------------------------------------
#  Where is everything? No exe: this script runs from Source\src\ (while
#  developing) or from a release folder, Builds\Doctor Who Story Checklist v<version>\ (or
#  wherever the release zip was unpacked), with assets\ beside it.
# ---------------------------------------------------------------------------
# WPF needs an STA thread. Started any other way, restart in Windows PowerShell with -STA.
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
    return
}

# One taskbar button with the tool's own icon (not PowerShell's), and pinning it pins the tool.
try {
    Add-Type -Namespace 'HomeTool' -Name 'Shell' -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
    [void][HomeTool.Shell]::SetCurrentProcessExplicitAppUserModelID($script:AppId)
} catch { Write-Verbose "No taskbar ID: $($_.Exception.Message)" }

$script:ProgramDir = Split-Path -Parent $PSCommandPath
$script:AssetsDir  = @((Join-Path $script:ProgramDir 'assets'), (Join-Path (Split-Path -Parent $script:ProgramDir) 'assets')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $script:AssetsDir) { $script:AssetsDir = Join-Path $script:ProgramDir 'assets' }

function Get-DataDir {
    <# Public tools: %APPDATA%\<App Name>. Never inside Source\ (keeps personal data out of git) or a
       release folder (each version has its own). DWSC_DATA_DIR overrides it (for tests). #>
    if ($env:DWSC_DATA_DIR) { return $env:DWSC_DATA_DIR }
    if (-not $script:IsPrivate) { return (Join-Path $env:APPDATA $script:AppName) }
    $up = Split-Path -Parent $script:ProgramDir
    if (@('Source', 'Builds') -contains (Split-Path -Leaf $up)) { return (Join-Path (Split-Path -Parent $up) 'Data') }
    return (Join-Path $script:ProgramDir 'Data')
}
$script:DataDir       = Get-DataDir
$script:SettingsPath  = Join-Path $script:DataDir 'settings.json'
$script:ChecklistPath = Join-Path $script:DataDir 'checklist.json'
$script:BackupsDir    = Join-Path $script:DataDir 'Backups'
$script:LogPath       = Join-Path $script:DataDir "$($script:AppName).log"
if (-not (Test-Path -LiteralPath $script:DataDir)) { New-Item -ItemType Directory -Path $script:DataDir -Force | Out-Null }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.IO.Compression, System.IO.Compression.FileSystem

# ---------------------------------------------------------------------------
#  Small helpers
# ---------------------------------------------------------------------------
function Write-AppLog {
    param([string]$Message)
    try { Add-Content -LiteralPath $script:LogPath -Value ('{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8 }
    catch { Write-Verbose "Couldn't write the log: $($_.Exception.Message)" }
}

function Get-AssetImage {
    <# A frozen image for a WPF Image or window Icon, or $null if the asset is missing. #>
    param([string]$Name)
    $path = Join-Path $script:AssetsDir $Name
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    if ($Name -like '*.ico') { return [Windows.Media.Imaging.BitmapFrame]::Create((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))), 'None', 'OnLoad') }   # every size of the .ico, so the taskbar and title bar get a sharp, full-size icon
    $img = New-Object Windows.Media.Imaging.BitmapImage
    $img.BeginInit()
    $img.StreamSource = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))
    $img.CacheOption = 'OnLoad'
    $img.EndInit(); $img.Freeze()
    return $img
}

function Get-AppSetting {
    <# Settings from settings.json in the data folder, with the defaults for anything unset. #>
    $s = [ordered]@{
        Look    = 'Light'    # Light, Dark or System
        Missing = 'True'     # show the missing-episode badges
        Sort    = 'Broadcast'
        Window  = ''         # where the window was last: left,top,width,height,maximised
    }
    if (Test-Path -LiteralPath $script:SettingsPath) {
        try {
            $j = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { if ($s.Contains($p.Name)) { $s[$p.Name] = [string]$p.Value } }
        } catch { Write-AppLog "settings.json couldn't be read: $($_.Exception.Message)" }
    }
    return $s
}

function Save-AppSetting {
    try { ConvertTo-Json -InputObject ([pscustomobject]$script:Settings) -Depth 3 | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8 }
    catch { Write-AppLog "settings.json couldn't be saved: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------------------
#  Look: Light, Dark or System (follow Windows), used from the next start.
#  The colour is fixed: it's chosen when the app is built, not in Settings.
#  The light and dark shades are worked out from it. (DWSC_PREVIEW_ACCENT is only for making colour previews.)
# ---------------------------------------------------------------------------
$script:Settings = Get-AppSetting
function Test-DarkLook {
    switch ($script:Settings.Look) {
        'Dark' { return $true }
        'System' {
            try { return ([int](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme -eq 0) }
            catch { return $false }   # no Windows look setting to read: use the light look
        }
        default { return $false }
    }
}
$script:Dark = Test-DarkLook
$script:AccentColour = '#1F4E8C'   # Police-box blue
if ($env:DWSC_PREVIEW_ACCENT -match '^#[0-9A-Fa-f]{6}$') { $script:AccentColour = $env:DWSC_PREVIEW_ACCENT }
function Get-Mix([string]$A, [string]$B, [double]$Part) {
    <# Colour A mixed with colour B: Part 0 is all B, 1 is all A. #>
    $ca = [Windows.Media.ColorConverter]::ConvertFromString($A); $cb = [Windows.Media.ColorConverter]::ConvertFromString($B)
    $m = { param($x, $y) [byte][Math]::Round($x * $Part + $y * (1 - $Part)) }
    return '#{0:X2}{1:X2}{2:X2}' -f (& $m $ca.R $cb.R), (& $m $ca.G $cb.G), (& $m $ca.B $cb.B)
}
$tint = if ($script:Dark) {
    @{ Accent = (Get-Mix $script:AccentColour '#FFFFFF' 0.55); Select = (Get-Mix $script:AccentColour '#121418' 0.45); Hover = (Get-Mix $script:AccentColour '#121418' 0.22); Band = (Get-Mix $script:AccentColour '#121418' 0.16) }
} else {
    @{ Accent = $script:AccentColour; Select = (Get-Mix $script:AccentColour '#FFFFFF' 0.16); Hover = (Get-Mix $script:AccentColour '#FFFFFF' 0.07); Band = (Get-Mix $script:AccentColour '#FFFFFF' 0.12) }
}
$script:Palette = if ($script:Dark) {
    @{ Page = '#121418'; Card = '#1A1D23'; Line = '#2C313A'; ScrollThumb = '#2C313A'; Ink = '#E6E9EF'; Soft = '#9AA2B1'; AccentInk = '#FFFFFF'
       Field = '#101216'; Good = '#4CC38A'; Warn = '#E8A93E'; Bad = '#F07178'; Gold = '#F2B33D' }
} else {
    @{ Page = '#F4F5F8'; Card = '#FFFFFF'; Line = '#D9DCE4'; ScrollThumb = '#858B97'; Ink = '#1B1F27'; Soft = '#5A6170'; AccentInk = '#FFFFFF'
       Field = '#FFFFFF'; Good = '#1E8A57'; Warn = '#9A5B00'; Bad = '#B3261E'; Gold = '#B7791F' }
}
foreach ($k in $tint.Keys) { $script:Palette[$k] = $tint[$k] }
$script:Palette['Fill'] = if ($script:Dark) { $script:Palette.Accent } else { $script:AccentColour }   # ticked boxes and progress bars
$script:BrushConv = New-Object Windows.Media.BrushConverter
function Get-Brush([string]$Key) { return $script:BrushConv.ConvertFromString($script:Palette[$Key]) }

function Set-TitleBar([Windows.Window]$Window) {
    <# A dark title bar in the dark look (Windows 10 20H1 and later; older Windows ignores it). #>
    if (-not $script:Dark) { return }
    try {
        if (-not ('DwscDwm' -as [type])) { Add-Type -Namespace '' -Name 'DwscDwm' -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s);' }
        $h = (New-Object Windows.Interop.WindowInteropHelper $Window).EnsureHandle()
        $on = 1; [void][DwscDwm]::DwmSetWindowAttribute($h, 20, [ref]$on, 4)
    } catch { Write-Verbose 'no dark title bar' }
}

function Expand-Xaml([string]$Xaml) {
    <# Puts the look's colours into a window's XAML ({Page}, {Ink} ...) and the shared styles in place of STYLES. #>
    $Xaml = $Xaml.Replace('STYLES', $script:Styles)
    foreach ($k in $script:Palette.Keys) { $Xaml = $Xaml.Replace("{$k}", $script:Palette[$k]) }
    return $Xaml
}

function New-XamlWindow {
    param([Parameter(Mandatory)][string]$Xaml, [Windows.Window]$Owner)
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml](Expand-Xaml $Xaml))))
    if ($Owner) { $w.Owner = $Owner; $w.Icon = $Owner.Icon }
    elseif ($script:AppIcon) { $w.Icon = $script:AppIcon }
    $w.Add_SourceInitialized({ Set-TitleBar $this })
    return $w
}
$script:AppIcon = Get-AssetImage 'Doctor-Who-Story-Checklist.ico'

# The little x inside a type-in box empties it (any TextBox using the ClearBox style).
[Windows.EventManager]::RegisterClassHandler([Windows.Controls.TextBox], [Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($s, $e)
        if ($e.OriginalSource -is [Windows.Controls.Button] -and $e.OriginalSource.Name -eq 'ClearX') { $s.Clear(); [void]$s.Focus(); $e.Handled = $true }
    })

# Shared styles: rounded buttons (normal and accent), slim scroll bars, text boxes (ClearBox has
# its own clear button), tick boxes, round choice buttons, drop-down lists, list rows and menus.
$script:Styles = @'
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="Padding" Value="14,6"/><Setter Property="Margin" Value="0,0,8,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Background" Value="{Select}"/><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Accent" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="{Fill}"/><Setter Property="Foreground" Value="{AccentInk}"/><Setter Property="BorderBrush" Value="{Fill}"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderThickness="0" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.88"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Opacity" Value="0.7"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Small" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Padding" Value="9,4"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="FontSize" Value="13"/>
    </Style>
    <Style x:Key="BuThumb" TargetType="Thumb">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Thumb">
        <Border x:Name="T" CornerRadius="4" Background="{ScrollThumb}"/>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="{Soft}"/></Trigger>
          <Trigger Property="IsDragging" Value="True"><Setter TargetName="T" Property="Background" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="BuPage" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/><Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Vertical">
          <Setter Property="Width" Value="12"/><Setter Property="MinWidth" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True" Width="6" HorizontalAlignment="Center" Margin="0,3">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Width" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Height" Value="12"/><Setter Property="MinHeight" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" Height="6" VerticalAlignment="Center" Margin="3,0">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Height" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{Field}"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="CaretBrush" Value="{Ink}"/><Setter Property="Padding" Value="8,0"/><Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6">
          <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <TextBlock x:Name="Tick" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="{AccentInk}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Box" Property="Background" Value="{Fill}"/><Setter TargetName="Box" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="BigTick" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Focusable" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <Border x:Name="Box" Width="26" Height="26" CornerRadius="13" Background="Transparent" BorderBrush="{Line}" BorderThickness="2">
          <TextBlock x:Name="Tick" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="13" FontWeight="Bold" Foreground="{AccentInk}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Box" Property="Background" Value="{Fill}"/><Setter TargetName="Box" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="ComboToggle" TargetType="ToggleButton">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToggleButton">
        <Border x:Name="B" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6">
          <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="{Soft}" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Height" Value="32"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,4,0,0"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox">
        <Grid>
          <ToggleButton Style="{StaticResource ComboToggle}" Focusable="False" ClickMode="Press"
                        IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"/>
          <ContentPresenter Content="{TemplateBinding SelectionBoxItem}" Margin="10,0,32,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
          <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
            <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4" Margin="0,4,0,0"
                    MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}">
              <ScrollViewer MaxHeight="380" VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer>
            </Border>
          </Popup>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,7" CornerRadius="4"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ListBoxItem">
      <Setter Property="Padding" Value="0"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="Foreground" Value="{Ink}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,7" CornerRadius="6" Margin="0,0,0,2"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ContextMenu">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContextMenu">
        <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4"><StackPanel IsItemsHost="True"/></Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="MenuItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
        <Border x:Name="B" Background="Transparent" Padding="12,7" CornerRadius="4"><ContentPresenter ContentSource="Header"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Label" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{Soft}"/><Setter Property="Margin" Value="0,10,0,4"/>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="8"/>
    </Style>
    <Style x:Key="ClearBox" TargetType="TextBox" BasedOn="{StaticResource {x:Type TextBox}}">
      <Setter Property="Height" Value="32"/><Setter Property="Padding" Value="8,0,30,0"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6">
          <Grid>
            <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            <Button x:Name="ClearX" Content="&#xE711;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="{Soft}" HorizontalAlignment="Right" VerticalAlignment="Top"
                    Margin="0,4,4,0" Width="22" Height="22" Padding="0" Cursor="Hand" ToolTip="Clear" Focusable="False">
              <Button.Template><ControlTemplate TargetType="Button">
                <Border x:Name="C" Background="Transparent" CornerRadius="4"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
                <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="C" Property="Background" Value="{Hover}"/></Trigger></ControlTemplate.Triggers>
              </ControlTemplate></Button.Template>
            </Button>
          </Grid>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="Text" Value=""><Setter TargetName="ClearX" Property="Visibility" Value="Collapsed"/></Trigger>
          <Trigger Property="IsReadOnly" Value="True"><Setter TargetName="ClearX" Property="Visibility" Value="Collapsed"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/><Setter TargetName="ClearX" Property="Visibility" Value="Collapsed"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Ring" Width="18" Height="18" CornerRadius="9" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <Ellipse x:Name="Dot" Width="8" Height="8" Fill="{AccentInk}" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Ring" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Ring" Property="Background" Value="{Fill}"/><Setter TargetName="Ring" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Dot" Property="Visibility" Value="Visible"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="{Accent}"/><Setter Property="Margin" Value="0,18,0,6"/>
    </Style>
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="6"/><Setter Property="Foreground" Value="{Fill}"/><Setter Property="Background" Value="{Line}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ProgressBar">
        <Grid>
          <Border x:Name="PART_Track" CornerRadius="3" Background="{TemplateBinding Background}"/>
          <Border x:Name="PART_Indicator" CornerRadius="3" Background="{TemplateBinding Foreground}" HorizontalAlignment="Left"/>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
'@

#region MESSAGES
# ---------------------------------------------------------------------------
#  Messages and questions in the app's own look (not Windows' grey MessageBox)
# ---------------------------------------------------------------------------
$script:MessageXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="Height" Width="500" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,18,22,16">
    <TextBlock x:Name="MsgText" TextWrapping="Wrap" LineHeight="21"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
      <Button x:Name="MsgYes" Style="{StaticResource Accent}" MinWidth="84" IsDefault="True"/>
      <Button x:Name="MsgNo" MinWidth="84" Margin="0" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

function Show-AppMessage {
    <# A message, or a question (with -NoText: $true for the first button). #>
    param([Parameter(Mandatory)][string]$Text, [string]$Title = $script:AppName, [string]$YesText = 'OK', [string]$NoText,
          [Windows.Window]$Owner = $script:Window)
    $w = New-XamlWindow $script:MessageXaml $Owner
    if (-not $Owner) { $w.WindowStartupLocation = 'CenterScreen' }
    $w.Title = $Title
    $w.FindName('MsgText').Text = $Text
    $yes = $w.FindName('MsgYes'); $no = $w.FindName('MsgNo')
    $yes.Content = $YesText
    if ($NoText) { $no.Content = $NoText } else { $no.Visibility = 'Collapsed'; $yes.Margin = '0'; $yes.IsCancel = $true }
    $script:MsgAnswer = $false
    $yes.Add_Click({ $script:MsgAnswer = $true; [Windows.Window]::GetWindow($this).Close() })
    $no.Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
    return $script:MsgAnswer
}
#endregion MESSAGES

#region ABOUT-BOX
# ---------------------------------------------------------------------------
#  About box (house style): logo, name, version, the one-line description,
#  the copyright and MIT licence, the repo link and where settings live.
# ---------------------------------------------------------------------------
$script:AboutXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="WidthAndHeight" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22" MaxWidth="460">
    <StackPanel Orientation="Horizontal">
      <Image x:Name="AboutLogo" Width="64" Height="64" Margin="0,0,16,0" RenderOptions.BitmapScalingMode="HighQuality"/>
      <StackPanel VerticalAlignment="Center">
        <TextBlock x:Name="AboutName" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="AboutVersion" Foreground="{Soft}"/>
      </StackPanel>
    </StackPanel>
    <TextBlock x:Name="AboutDescription" TextWrapping="Wrap" Margin="0,14,0,0"/>
    <TextBlock x:Name="AboutList" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock x:Name="AboutData" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock Margin="0,10,0,0"><Hyperlink x:Name="AboutRepo" Foreground="{Accent}"><Run x:Name="AboutRepoText"/></Hyperlink></TextBlock>
    <TextBlock x:Name="AboutCopyright" Margin="0,4,0,0" Foreground="{Soft}"/>
    <Button x:Name="AboutClose" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,16,0,0" IsDefault="True" IsCancel="True"/>
  </StackPanel>
</Window>
'@

function Show-About {
    param([Windows.Window]$Owner)
    $w = New-XamlWindow $script:AboutXaml $Owner
    $w.Title = "About $script:AppName"
    $w.FindName('AboutLogo').Source       = Get-AssetImage 'Doctor-Who-Story-Checklist.png'
    $w.FindName('AboutName').Text         = $script:AppName
    $w.FindName('AboutVersion').Text      = "Version $script:AppVersion"
    $w.FindName('AboutDescription').Text  = $script:Description
    $w.FindName('AboutList').Text         = "The story list ($($script:BuiltInCount) TV stories) is made from Wikipedia's Doctor Who episode lists (CC BY-SA 4.0). Doctor Who is a BBC programme; this app isn't made by or linked with the BBC."
    $w.FindName('AboutData').Text         = "Your checklist and settings: $script:DataDir"
    $w.FindName('AboutRepoText').Text     = $script:RepoUrl
    $w.FindName('AboutRepo').NavigateUri  = [Uri]$script:RepoUrl
    $w.FindName('AboutRepo').Add_RequestNavigate({ param($s, $e) Start-Process $e.Uri.AbsoluteUri; $e.Handled = $true })
    $w.FindName('AboutCopyright').Text    = "$script:Copyright  ·  MIT licence"
    $w.FindName('AboutClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}
#endregion ABOUT-BOX

# ---------------------------------------------------------------------------
#  Help
# ---------------------------------------------------------------------------
$script:HelpText = @'
=== Getting started
## What it does
Doctor Who Story Checklist lists every Doctor Who story on television from the First Doctor to the Eleventh, from An Unearthly Child in 1963 to The Time of the Doctor in 2013, with the 1981 spin-off K9 and Company, in the order they were first shown. Tick the ones you own, say what you own them on and keep notes, and watch the progress bars fill up Doctor by Doctor.
## The list
The Doctor Who stories are grouped by season (1963 to 1989) and series (2005 to 2013), with the specials and the 1996 TV film in their place; K9 and Company comes last. Each row has the story number, the title, the Doctor (or the spin-off), the year, how many parts and the writer.
- Click the round tick at the start of a row (or press Space) to say you own that story. Click it again to take the tick off.
- The tabs show Everything, Own, Still to get, Missing (the stories with missing episodes) and My stories.
- The list on the left shows one Doctor's stories, or K9 and Company, with how many of them you own.
- Find shows only the stories with all the words you type (title, writer, Doctor, season, the summary and your notes); Clear empties it.
- Sort puts them in broadcast order or A to Z.

=== Your stories
## A story's details
Pick a story to see what happens in it (a short summary; click it to read a longer one), when it was first shown, how many parts it has and who wrote it. Below that is your checklist for it:
- I own it: the same as the round tick in the list.
- On: VHS, DVD, Blu-ray, Digital or Audio (tick as many as you like; ticking one ticks I own it too).
- In box sets: the DVD and Blu-ray sets the story is in, if any.
- Notes: anything you like. It's saved as you type.
Everything is saved straight away; there's no Save button.
## Box sets
Box sets, near the bottom of the list on the left, lists the DVD and Blu-ray sets: every season of The Collection on Blu-ray, the classic DVD box sets (such as The Key to Time and The E-Space Trilogy), and compilations such as Regeneration.
- Tick a set (or press Space) when you own it, and every story in it is ticked as owned too.
- Its details list the stories in it, which of them you own, and what the set is on (for a set that came out on DVD and Blu-ray, tick the one you have; the stories get that tick too).
- Taking a set's tick off leaves its stories ticked, in case you have them some other way; take those ticks off one by one if you need to.
## Missing episodes
In the 1960s and 70s the BBC wiped many old tapes, and 95 episodes from 26 classic stories are still missing. Those stories have a badge saying how many episodes are missing, and the details say which ones and whether the missing episodes have been made as animation. The Missing tab lists them all. You can turn the badges off in Settings.
## My stories
Add story puts in anything that isn't on the list: a documentary, an audio drama, a book, or a new episode that's come out since this version of the app. Give it a title and, if you like, what kind it is, which Doctor, the range or series, a number and a year.
- My stories are listed after the TV stories, grouped by kind, and you tick them off the same way.
- Change... and Remove are in their details.
- When the My stories tab is empty, Add a story there does the same as Add story.

=== More
## Export and backups
- Export... saves the whole list, with your ticks and notes, as a spreadsheet (CSV, opens in Excel), or just the stories you own.
- Backup... saves your checklist as one zip file, and Restore a backup puts one back (what you had is saved first in the Backups folder, just in case).
## Settings
- Show the missing-episode badges (untick it to hide the badges).
- The look (Light, Dark or the same as Windows; the look is used from the next start).
- Settings stays open after Save, so you can change something else; Close shuts it.
## Where your checklist is kept
Everything you tick is kept on this PC in %APPDATA%\Doctor Who Story Checklist: checklist.json, settings.json and the Backups folder. About shows the full path. Nothing is sent anywhere.
The story list, the short summaries and the box sets come with the app and are made from Wikipedia's Doctor Who and K-9 and Company articles and its list of Doctor Who home video releases. Doctor Who is a BBC programme; this app isn't made by or linked with the BBC.
'@

function Show-StoryPlot($Story) {
    <# The longer summary of a story, in a window of its own (click the short one in the details). #>
    if (-not $Story -or -not $Story.Plot) { return }
    $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="620" SizeToContent="Height" MaxHeight="700" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <DockPanel Margin="22,16,22,16">
    <TextBlock x:Name="PlotHead" DockPanel.Dock="Top" Foreground="{Accent}" FontSize="12" FontWeight="SemiBold"/>
    <TextBlock x:Name="PlotTitle" DockPanel.Dock="Top" FontSize="21" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,2,0,0"/>
    <TextBlock x:Name="PlotWho" DockPanel.Dock="Top" Foreground="{Soft}" TextWrapping="Wrap" Margin="0,2,0,12"/>
    <DockPanel DockPanel.Dock="Bottom" Margin="0,16,0,0">
      <Button x:Name="PlotClose" DockPanel.Dock="Right" Content="Close" MinWidth="80" Margin="0" IsCancel="True" IsDefault="True"/>
      <TextBlock x:Name="PlotSource" Text="Summary from Wikipedia (CC BY-SA 4.0)" Foreground="{Soft}" FontSize="12" VerticalAlignment="Center"/>
    </DockPanel>
    <ScrollViewer VerticalScrollBarVisibility="Auto"><TextBlock x:Name="PlotText" TextWrapping="Wrap" LineHeight="22" Margin="0,0,8,0"/></ScrollViewer>
  </DockPanel>
</Window>
'@
    $w = New-XamlWindow $x $script:Window
    $w.Title = $Story.Title
    $w.FindName('PlotHead').Text = $script:UI.DtHead.Text
    $w.FindName('PlotTitle').Text = $Story.Title
    $w.FindName('PlotWho').Text = $script:UI.DtDoctor.Text
    $w.FindName('PlotText').Text = $Story.Plot
    if ($Story.Plot -eq $Story.Summary) { $w.FindName('PlotSource').Visibility = 'Collapsed' }
    $w.FindName('PlotClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}

function Show-Help {
    <# Help, one page per topic (buttons along the top). -Topic opens a page, such as More. #>
    param([string]$Topic = 'Getting started', $Owner = $script:Window)
    $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1100" Height="880" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14.5" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <DockPanel Margin="24,18,24,16">
    <WrapPanel x:Name="HelpTabs" DockPanel.Dock="Top" Margin="0,0,0,14"/>
    <Button x:Name="HelpClose" DockPanel.Dock="Bottom" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,14,0,0" IsCancel="True" IsDefault="True"/>
    <Border BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="0,10,0,0">
      <ScrollViewer x:Name="HelpScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="HelpHost" Margin="0,0,14,0" MaxWidth="880" HorizontalAlignment="Left"/></ScrollViewer>
    </Border>
  </DockPanel>
</Window>
'@
    $w = New-XamlWindow $x $Owner
    $w.Title = "$script:AppName Help"
    $pages = [ordered]@{}
    $name = ''
    foreach ($line in ($script:HelpText -split "`r?`n")) {
        if ($line -match '^=== (.+)$') { $name = $Matches[1]; $pages[$name] = New-Object System.Collections.Generic.List[string]; continue }
        if ($name) { $pages[$name].Add($line) }
    }
    $state = @{ Window = $w; Pages = $pages; Host = $w.FindName('HelpHost'); Scroll = $w.FindName('HelpScroll'); Tabs = $w.FindName('HelpTabs'); Buttons = @{} }
    $state.Show = {
        param($st, [string]$Page)
        $hostPanel = $st.Host
        $hostPanel.Children.Clear()
        foreach ($k in $st.Buttons.Keys) {
            $b = $st.Buttons[$k]
            if ($k -eq $Page) { $b.Style = $st.Window.FindResource('Accent') } else { $b.ClearValue([Windows.FrameworkElement]::StyleProperty) }
        }
        $title = New-Object Windows.Controls.TextBlock
        $title.Text = $Page; $title.FontSize = 22; $title.FontWeight = 'SemiBold'; $title.Margin = '0,0,0,4'
        [void]$hostPanel.Children.Add($title)
        foreach ($line in $st.Pages[$Page]) {
            if (-not $line.Trim()) { continue }
            $tb = New-Object Windows.Controls.TextBlock
            $tb.TextWrapping = 'Wrap'; $tb.LineHeight = 22
            if ($line -match '^## (.+)$') {
                $tb.Text = $Matches[1]; $tb.FontWeight = 'SemiBold'; $tb.FontSize = 16; $tb.Foreground = Get-Brush 'Accent'; $tb.Margin = '0,16,0,6'
                [void]$hostPanel.Children.Add($tb); continue
            }
            $mark = ''
            if ($line -match '^(\d+)\. (.+)$') { $mark = "$($Matches[1])."; $line = $Matches[2] }
            elseif ($line -match '^- (.+)$') { $mark = [string][char]0x2022; $line = $Matches[1] }
            if ($mark) {
                $row = New-Object Windows.Controls.DockPanel
                $row.Margin = '6,2,0,4'
                $m = New-Object Windows.Controls.TextBlock
                $m.Text = $mark; $m.Width = 26; $m.Foreground = Get-Brush 'Accent'; $m.FontWeight = 'SemiBold'; $m.LineHeight = 22
                [Windows.Controls.DockPanel]::SetDock($m, 'Left')
                $tb.Text = $line
                [void]$row.Children.Add($m); [void]$row.Children.Add($tb)
                [void]$hostPanel.Children.Add($row); continue
            }
            $tb.Text = $line; $tb.Margin = '0,0,0,6'
            [void]$hostPanel.Children.Add($tb)
        }
        $st.Scroll.ScrollToTop()
    }
    foreach ($p in $pages.Keys) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $p; $b.Margin = '0,0,8,8'; $b.MinWidth = 90; $b.Tag = @{ St = $state; Page = $p }
        $b.Add_Click({ & $this.Tag.St.Show $this.Tag.St $this.Tag.Page })
        $state.Buttons[$p] = $b
        [void]$state.Tabs.Children.Add($b)
    }
    if (-not $pages.Contains($Topic)) { $Topic = @($pages.Keys)[0] }
    & $state.Show $state $Topic
    $w.FindName('HelpClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}

#region DATA
# ---------------------------------------------------------------------------
#  The stories (assets\stories.json, comes with the app) and your checklist
#  (checklist.json in the data folder: a mark for each story you've ticked,
#  and the stories you added yourself).
# ---------------------------------------------------------------------------
$script:UK  = [Globalization.CultureInfo]::GetCultureInfo('en-GB')
$script:Inv = [Globalization.CultureInfo]::InvariantCulture
$script:Doctors = @(
    @{ N = 1; Name = 'First'; Actor = 'William Hartnell' }, @{ N = 2; Name = 'Second'; Actor = 'Patrick Troughton' }, @{ N = 3; Name = 'Third'; Actor = 'Jon Pertwee' },
    @{ N = 4; Name = 'Fourth'; Actor = 'Tom Baker' }, @{ N = 5; Name = 'Fifth'; Actor = 'Peter Davison' }, @{ N = 6; Name = 'Sixth'; Actor = 'Colin Baker' },
    @{ N = 7; Name = 'Seventh'; Actor = 'Sylvester McCoy' }, @{ N = 8; Name = 'Eighth'; Actor = 'Paul McGann' }, @{ N = 9; Name = 'Ninth'; Actor = 'Christopher Eccleston' },
    @{ N = 10; Name = 'Tenth'; Actor = 'David Tennant' }, @{ N = 11; Name = 'Eleventh'; Actor = 'Matt Smith' })
$script:Formats = @('VHS', 'DVD', 'Blu-ray', 'Digital', 'Audio')
$script:Kinds   = @('TV episode', 'Audio drama', 'Book', 'Comic', 'Documentary', 'Box set', 'Other')
$script:KindGroups = @{ 'TV episode' = 'TV episodes'; 'Audio drama' = 'Audio dramas'; 'Book' = 'Books'; 'Comic' = 'Comics'; 'Documentary' = 'Documentaries'; 'Box set' = 'Box sets'; 'Other' = 'Other' }
$script:Stories = New-Object 'System.Collections.Generic.List[object]'
$script:Marks   = @{}
$script:Mine    = New-Object 'System.Collections.Generic.List[object]'

function Get-Today { if ($env:DWSC_TODAY) { return [datetime]::ParseExact($env:DWSC_TODAY, 'yyyy-MM-dd', $script:Inv) }; return (Get-Date).Date }
function Get-Int($Value) { $n = 0; if ([int]::TryParse("$Value", [ref]$n)) { return $n }; return 0 }
function New-Id { return 'M' + [guid]::NewGuid().ToString('N').Substring(0, 12) }
function Get-DoctorName([int]$N) { if ($N -ge 1 -and $N -le $script:Doctors.Count) { return "$($script:Doctors[$N - 1].Name) Doctor" }; return '' }

$script:Shows = @('Doctor Who', 'K9 and Company')

function Get-SortKey($Story) {
    <# Broadcast order, Doctor Who first and then each spin-off: S104 < S108x (Shada) < S109; S160a < S160b. #>
    $show = [Math]::Max(0, [array]::IndexOf($script:Shows, $Story.Show))
    if ($Story.Id -match '^[A-Z](\d+)(x?)([a-f]?)$') { return ('{0}{1:D4}{2}{3}' -f $show, [int]$Matches[1], $(if ($Matches[2]) { '5' } else { '0' }), $(if ($Matches[3]) { $Matches[3] } else { '-' })) }
    return "$($show)9999"
}

function Read-Stories {
    <# The built-in list. Each story: Id, No, Title, DoctorNo (0 for the spin-offs), Show, Season, Era, Special, Aired, Parts, Writer, Note, Missing... #>
    $path = Join-Path $script:AssetsDir 'stories.json'
    if (-not (Test-Path -LiteralPath $path)) { throw "The story list is missing: $path" }
    $j = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:Stories.Clear()
    $years = @{}
    foreach ($s in $j.Stories) {
        $show = if ($s.Show) { [string]$s.Show } else { 'Doctor Who' }
        $year = if ($s.Aired) { [int]$s.Aired.Substring(0, 4) } elseif ($s.Year) { [int]$s.Year } elseif ($s.Title -eq 'Shada') { 1979 } else { 0 }
        $key = "$show|$($s.Season)"
        if ($year) { if (-not $years[$key]) { $years[$key] = @($year, $year) } else { $years[$key] = @([Math]::Min($years[$key][0], $year), [Math]::Max($years[$key][1], $year)) } }
        $st = [pscustomobject]@{
                Id = [string]$s.Id; No = [string]$s.No; Title = [string]$s.Title; DoctorNo = [int]$s.DoctorNo; Show = $show; Season = [string]$s.Season; Era = [string]$s.Era
                Special = [bool]$s.Special; Aired = [string]$s.Aired; Year = $year; Parts = $(if ($s.Parts) { [int]$s.Parts } else { 0 }); Writer = [string]$s.Writer
                Note = [string]$s.Note; Summary = [string]$s.Summary; Plot = $(if ($s.Plot) { [string]$s.Plot } else { [string]$s.Summary }); Missing = $(if ($s.Missing) { [int]$s.Missing } else { 0 }); MissingWhich = [string]$s.MissingWhich; Animated = $(if ($s.Animated) { [int]$s.Animated } else { 0 })
                Mine = $false; Kind = 'TV episode'; Range = ''; Order = ''; Group = ''; IsSet = $false }
        $st.Order = Get-SortKey $st
        $script:Stories.Add($st)
    }
    foreach ($s in $script:Stories) {
        $y = $years["$($s.Show)|$($s.Season)"]
        $span = if (-not $y) { '' } elseif ($y[0] -eq $y[1]) { "$($y[0])" } else { "$($y[0])–$($y[1])" }
        $s.Group = if ($s.Era -eq 'Film') { 'The TV film  ·  1996' }
                   elseif ($s.Show -eq 'K9 and Company') { "K9 and Company  ·  $span" }
                   elseif ($s.Show -ne 'Doctor Who') { "$($s.Show): $($s.Season)  ·  $span" }
                   elseif ($s.Season -match '^Specials') { $s.Season } else { "$($s.Season)  ·  $span" }
    }
    $script:BuiltInCount = $script:Stories.Count
}

$script:Sets = New-Object 'System.Collections.Generic.List[object]'
$script:SetKinds = @('The Collection (Blu-ray)', 'Classic box set', 'Complete series', 'Compilation')
$script:SetGroups = @{ 'The Collection (Blu-ray)' = 'The Collection on Blu-ray: whole classic seasons'; 'Classic box set' = 'Classic DVD box sets'; 'Complete series' = 'Complete series and specials'; 'Compilation' = 'Compilations' }

function Read-Sets {
    <# The DVD and Blu-ray sets (assets\sets.json, comes with the app). Each set looks like a story to the list, with IsSet and the Ids of its stories. #>
    $script:Sets.Clear()
    $path = Join-Path $script:AssetsDir 'sets.json'
    if (-not (Test-Path -LiteralPath $path)) { Write-AppLog "No box set list: $path"; return }
    $j = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $known = @{}; foreach ($s in $script:Stories) { $known[$s.Id] = $s }
    $script:StoryById = $known
    $n = 0
    foreach ($b in $j.Sets) {
        $n++
        $ids = @(@($b.Stories) | Where-Object { $known.ContainsKey("$_") } | ForEach-Object { "$_" })
        if (-not $ids.Count) { continue }
        $kind = if ($script:SetKinds -contains "$($b.Kind)") { "$($b.Kind)" } else { 'Compilation' }
        $fmts = @(@($b.Formats) | Where-Object { $script:Formats -contains "$_" } | ForEach-Object { "$_" })
        if (-not $fmts.Count) { $fmts = @('DVD') }
        $script:Sets.Add([pscustomobject]@{
                Id = "B:$($b.Id)"; No = ''; Title = [string]$b.Name; DoctorNo = 0; Show = ''; Season = ''; Era = 'Set'
                Special = $false; Aired = ''; Year = $(if ($b.Year) { [int]$b.Year } else { 0 }); Parts = 0; Writer = ''; Note = [string]$b.Note; Summary = ''; Plot = ''
                Missing = 0; MissingWhich = ''; Animated = 0; Mine = $false; Kind = $kind; Range = ''
                Order = ('B{0}{1:D4}' -f [array]::IndexOf($script:SetKinds, $kind), $n); Group = $script:SetGroups[$kind]
                IsSet = $true; Formats = $fmts; StoryIds = $ids })
    }
    # Each story knows the sets it's in
    $script:InSets = @{}
    foreach ($b in $script:Sets) { foreach ($id in $b.StoryIds) { if (-not $script:InSets[$id]) { $script:InSets[$id] = @() }; $script:InSets[$id] += $b } }
}

function Get-SetStories($Set) { return @($Set.StoryIds | ForEach-Object { $script:StoryById[$_] } | Where-Object { $_ }) }
function Get-SetOwnCount($Set) { return @($Set.StoryIds | Where-Object { $m = Find-Mark $_; $m -and $m.Own }).Count }

function ConvertTo-Mark($o) {
    $on = @(@($o.On) | Where-Object { $script:Formats -contains "$_" } | ForEach-Object { "$_" })
    return [pscustomobject]@{ Own = ([bool]$o.Own -or $on.Count -gt 0); On = $on; Notes = "$($o.Notes)" }
}

function ConvertTo-MyStory($o) {
    $kind = if ($script:Kinds -contains "$($o.Kind)") { "$($o.Kind)" } else { 'Other' }
    $doc = Get-Int $o.DoctorNo; if ($doc -lt 0 -or $doc -gt $script:Doctors.Count) { $doc = 0 }
    $year = Get-Int $o.Year
    return [pscustomobject]@{
        Id = $(if ("$($o.Id)" -match '^M\w+$') { "$($o.Id)" } else { New-Id }); No = "$($o.No)"; Title = "$($o.Title)"; DoctorNo = $doc; Show = ''; Season = ''; Era = 'Mine'
        Special = $false; Aired = ''; Year = $year; Parts = 0; Writer = "$($o.Writer)"; Note = ''; Summary = ''; Plot = ''; Missing = 0; MissingWhich = ''; Animated = 0
        Mine = $true; Kind = $kind; Range = "$($o.Range)"; Order = ''; Group = ''; IsSet = $false }
}

function Set-MyOrder {
    <# My stories come after the TV stories, grouped by kind, then by range, number, year and title. #>
    foreach ($m in $script:Mine) {
        $k = [array]::IndexOf($script:Kinds, $m.Kind)
        $num = Get-Int ($m.No -replace '\D.*$', '')
        $m.Order = 'Z{0}|{1}|{2:D6}|{3:D4}|{4}' -f $k, $m.Range.ToLowerInvariant(), $num, $m.Year, $m.Title.ToLowerInvariant()
        $m.Group = 'My stories: ' + $script:KindGroups[$m.Kind]
    }
}

function Read-Checklist {
    $script:Marks = @{}
    $script:Mine.Clear()
    if (Test-Path -LiteralPath $script:ChecklistPath) {
        try {
            $j = Get-Content -LiteralPath $script:ChecklistPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($j.Marks) { foreach ($p in $j.Marks.PSObject.Properties) { $script:Marks[$p.Name] = ConvertTo-Mark $p.Value } }
            foreach ($m in @($j.MyStories)) { if ($m -and "$($m.Title)".Trim()) { $script:Mine.Add((ConvertTo-MyStory $m)) } }
        } catch {
            Write-AppLog "checklist.json couldn't be read: $($_.Exception.Message)"
            $bad = Join-Path $script:DataDir "checklist (couldn't be read) $((Get-Date).ToString('yyyy-MM-dd HHmmss')).json"
            Copy-Item -LiteralPath $script:ChecklistPath -Destination $bad -Force
            [void](Show-AppMessage "Your checklist couldn't be read, so the app has started with an empty one. The file it couldn't read is kept as:`n$bad")
        }
    }
    Set-MyOrder
}

function Save-Checklist {
    $marks = [ordered]@{}
    foreach ($k in ($script:Marks.Keys | Sort-Object)) {
        $m = $script:Marks[$k]
        if (-not ($m.Own -or $m.On.Count -or $m.Notes)) { continue }   # nothing ticked: no need to keep it
        $marks[$k] = [ordered]@{ Own = $m.Own; On = @($m.On); Notes = $m.Notes }
    }
    $mine = foreach ($s in $script:Mine) { [ordered]@{ Id = $s.Id; Title = $s.Title; Kind = $s.Kind; DoctorNo = $s.DoctorNo; Range = $s.Range; No = $s.No; Year = $s.Year; Writer = $s.Writer } }
    $doc = [ordered]@{ App = $script:AppName; Saved = (Get-Date).ToString('s'); Marks = $marks; MyStories = @($mine) }
    $json = ConvertTo-Json -InputObject $doc -Depth 6
    $tmp = "$script:ChecklistPath.tmp"
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false))
    Move-Item -LiteralPath $tmp -Destination $script:ChecklistPath -Force
}

function Get-Mark([string]$Id) {
    if (-not $script:Marks.ContainsKey($Id)) { $script:Marks[$Id] = [pscustomobject]@{ Own = $false; On = @(); Notes = '' } }
    return $script:Marks[$Id]
}
function Find-Mark([string]$Id) { if ($script:Marks.ContainsKey($Id)) { return $script:Marks[$Id] }; return $null }
function Test-Own($Story) { $m = Find-Mark $Story.Id; return [bool]($m -and $m.Own) }

function Get-AllStories { return @($script:Stories.ToArray()) + @($script:Mine.ToArray()) }

function Test-Words([string]$Haystack, [string[]]$Words) {
    foreach ($w in $Words) { if ($Haystack.IndexOf($w, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false } }
    return $true
}
#endregion DATA

#region FORMS
# ---------------------------------------------------------------------------
#  Add or change one of my stories
# ---------------------------------------------------------------------------
$script:MyStoryXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="560" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,10,22,16">
    <TextBlock Text="Title" Style="{StaticResource Label}"/>
    <TextBox x:Name="FTitle" Height="32"/>
    <Grid Margin="0,0,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
      <StackPanel>
        <TextBlock Text="Kind" Style="{StaticResource Label}"/>
        <ComboBox x:Name="FKind" Margin="0"/>
      </StackPanel>
      <StackPanel Grid.Column="2">
        <TextBlock Text="Doctor" Style="{StaticResource Label}"/>
        <ComboBox x:Name="FDoctor" Margin="0"/>
      </StackPanel>
    </Grid>
    <TextBlock Text="Range or series (if it has one)" Style="{StaticResource Label}"/>
    <TextBox x:Name="FRange" Height="32" ToolTip="Such as a box set's name, or Target novels"/>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
      <StackPanel>
        <TextBlock Text="Number (if it has one)" Style="{StaticResource Label}"/>
        <TextBox x:Name="FNo" Height="32"/>
      </StackPanel>
      <StackPanel Grid.Column="2">
        <TextBlock Text="Year" Style="{StaticResource Label}"/>
        <TextBox x:Name="FYear" Height="32"/>
      </StackPanel>
    </Grid>
    <TextBlock Text="Written by" Style="{StaticResource Label}"/>
    <TextBox x:Name="FWriter" Height="32"/>
    <DockPanel Margin="0,20,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="BtnOk" Content="Save" Style="{StaticResource Accent}" MinWidth="90" IsDefault="True"/>
        <Button x:Name="BtnCancel" Content="Cancel" MinWidth="90" Margin="0" IsCancel="True"/>
      </StackPanel>
      <TextBlock x:Name="FMessage" Foreground="{Bad}" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
    </DockPanel>
  </StackPanel>
</Window>
'@

function Show-EditMyStory {
    <# Add (no $Story) or change one of my stories. Returns the story, or $null if cancelled. #>
    param($Story)
    $w = New-XamlWindow $script:MyStoryXaml $script:Window
    $w.Title = if ($Story) { 'Change my story' } else { 'Add a story' }
    $f = @{}
    foreach ($n in 'FTitle', 'FKind', 'FDoctor', 'FRange', 'FNo', 'FYear', 'FWriter', 'FMessage', 'BtnOk', 'BtnCancel') { $f[$n] = $w.FindName($n) }
    foreach ($k in $script:Kinds) { [void]$f.FKind.Items.Add($k) }
    [void]$f.FDoctor.Items.Add('No Doctor, or more than one')
    foreach ($d in $script:Doctors) { [void]$f.FDoctor.Items.Add("$($d.Name) Doctor ($($d.Actor))") }
    if ($Story) {
        $f.FTitle.Text = $Story.Title; $f.FKind.SelectedItem = $Story.Kind; $f.FDoctor.SelectedIndex = $Story.DoctorNo
        $f.FRange.Text = $Story.Range; $f.FNo.Text = $Story.No; $f.FYear.Text = $(if ($Story.Year) { "$($Story.Year)" } else { '' }); $f.FWriter.Text = $Story.Writer
    } else { $f.FKind.SelectedItem = 'TV episode'; $f.FDoctor.SelectedIndex = 0 }
    $script:EditResult = $null
    $f.BtnCancel.Add_Click({ $w.Close() })
    $f.BtnOk.Add_Click({
            $t = $f.FTitle.Text.Trim()
            if (-not $t) { $f.FMessage.Text = 'Give it a title.'; $f.FTitle.Focus() | Out-Null; return }
            $y = $f.FYear.Text.Trim()
            if ($y -and ($y -notmatch '^\d{4}$' -or [int]$y -lt 1900 -or [int]$y -gt (Get-Today).Year + 2)) { $f.FMessage.Text = 'The year: four figures, such as 1999 (or leave it empty).'; $f.FYear.Focus() | Out-Null; return }
            $s = if ($Story) { $Story } else { ConvertTo-MyStory ([pscustomobject]@{ Title = $t }) }
            $s.Title = $t; $s.Kind = [string]$f.FKind.SelectedItem; $s.DoctorNo = [Math]::Max(0, $f.FDoctor.SelectedIndex)
            $s.Range = $f.FRange.Text.Trim(); $s.No = $f.FNo.Text.Trim(); $s.Year = Get-Int $y; $s.Writer = $f.FWriter.Text.Trim()
            $script:EditResult = $s
            $w.Close()
        })
    $w.Add_ContentRendered({ $f.FTitle.Focus() | Out-Null })
    [void]$w.ShowDialog()
    return $script:EditResult
}

$script:SettingsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="540" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,8,22,16">
    <TextBlock Text="The list" Style="{StaticResource Section}"/>
    <CheckBox x:Name="StMissing" Content="Show the missing-episode badges" Margin="0,4,0,0"/>
    <TextBlock Text="Look" Style="{StaticResource Section}"/>
    <StackPanel Orientation="Horizontal">
      <RadioButton x:Name="StLight" Content="Light" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StDark" Content="Dark" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StSystem" Content="The same as Windows" GroupName="Look" Margin="0,4,0,0"/>
    </StackPanel>
    <TextBlock Text="The look is used the next time the app starts." Foreground="{Soft}" FontSize="12" Margin="0,10,0,0"/>
    <DockPanel Margin="0,18,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="BtnSave" Content="Save" Style="{StaticResource Accent}" MinWidth="90" IsDefault="True"/>
        <Button x:Name="BtnClose" Content="Close" MinWidth="90" Margin="0" IsCancel="True"/>
      </StackPanel>
      <TextBlock x:Name="StMessage" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
    </DockPanel>
  </StackPanel>
</Window>
'@

function Show-Settings {
    <# Settings: stays open after Save (house rule); Close shuts it. #>
    $w = New-XamlWindow $script:SettingsXaml $script:Window
    $w.Title = 'Settings'
    $f = @{}
    foreach ($n in 'StMissing', 'StLight', 'StDark', 'StSystem', 'StMessage', 'BtnSave', 'BtnClose') { $f[$n] = $w.FindName($n) }
    $f.StMissing.IsChecked = ($script:Settings.Missing -ne 'False')
    switch ($script:Settings.Look) { 'Dark' { $f.StDark.IsChecked = $true } 'System' { $f.StSystem.IsChecked = $true } default { $f.StLight.IsChecked = $true } }
    $clear = { $f.StMessage.Text = '' }
    foreach ($b in $f.StMissing, $f.StLight, $f.StDark, $f.StSystem) { $b.Add_Click($clear) }
    $f.BtnClose.Add_Click({ $w.Close() })
    $f.BtnSave.Add_Click({
            $script:Settings.Missing = if ($f.StMissing.IsChecked) { 'True' } else { 'False' }
            $script:Settings.Look = if ($f.StDark.IsChecked) { 'Dark' } elseif ($f.StSystem.IsChecked) { 'System' } else { 'Light' }
            Save-AppSetting
            Show-Stories -Keep
            $f.StMessage.Foreground = Get-Brush 'Good'
            $f.StMessage.Text = if ($script:Settings.Look -ne $script:StartLook) { 'Saved. The new look is used the next time the app starts.' } else { 'Saved.' }
        })
    [void]$w.ShowDialog()
}
#endregion FORMS

#region EXPORT
# ---------------------------------------------------------------------------
#  Spreadsheets and backups
# ---------------------------------------------------------------------------
function Get-ExcelText([string]$Value) {
    <# Excel turns 1-2 into a date and 007 into 7: values like those are written as ="..." so they stay as typed. #>
    $v = "$Value"
    if ($v -match '^\s*[-+]?[\d\s./:,-]+\s*$' -and $v -notmatch '^[1-9]\d{0,14}$') { return '="' + $v.Replace('"', '""') + '"' }
    if ($v -match '^[=+\-@]') { return '="' + $v.Replace('"', '""') + '"' }
    return $v
}

function Write-Csv([string]$Path, [string[]]$Head, [object[]]$Rows) {
    $q = { param($s) '"' + "$s".Replace('"', '""') + '"' }
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine((($Head | ForEach-Object { & $q $_ }) -join ','))
    foreach ($r in $Rows) {
        $cells = foreach ($k in $r.Keys) { & $q (Get-ExcelText (("$($r[$k])") -replace "`r?`n", ' ')) }
        [void]$sb.AppendLine(($cells -join ','))
    }
    [IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object Text.UTF8Encoding $true))
}

function Get-SavePath([string]$Title, [string]$Filter, [string]$Name, [string]$Path) {
    if ($Path) { return $Path }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = $Title; $dlg.Filter = $Filter; $dlg.FileName = $Name
    if ($dlg.ShowDialog($script:Window)) { return $dlg.FileName }
    return $null
}

function Export-ChecklistCsv {
    param([string]$Path, [ValidateSet('All', 'Own')][string]$Which = 'All')   # Own: only the stories you own
    $name = if ($Which -eq 'All') { 'Doctor Who checklist' } else { 'Doctor Who - what I own' }
    $file = Get-SavePath 'Save the checklist as a spreadsheet' 'CSV spreadsheet (opens in Excel)|*.csv' "$name $((Get-Today).ToString('yyyy-MM-dd')).csv" $Path
    if (-not $file) { return }
    $rows = foreach ($s in (Get-AllStories | Sort-Object Order)) {
        $m = Find-Mark $s.Id
        if ($Which -eq 'Own' -and -not ($m -and $m.Own)) { continue }
        [ordered]@{ Show = $(if ($s.Mine) { 'My stories' } else { $s.Show }); No = $s.No; Title = $s.Title; Doctor = (Get-DoctorName $s.DoctorNo); Season = $(if ($s.Mine) { (@($s.Kind, $s.Range) | Where-Object { $_ }) -join ': ' } else { $s.Season })
            Year = $(if ($s.Aired) { [datetime]::ParseExact($s.Aired, 'yyyy-MM-dd', $script:Inv).ToString('dd/MM/yyyy') } elseif ($s.Year) { "$($s.Year)" } else { '' })
            Parts = $(if ($s.Parts) { "$($s.Parts)" } else { '' }); Writer = $s.Writer
            Missing = $(if ($s.Missing) { "$($s.Missing) of $($s.Parts)" } else { '' })
            Own = $(if ($m -and $m.Own) { 'Yes' } else { '' }); On = $(if ($m) { $m.On -join ', ' } else { '' }); Notes = $(if ($m) { $m.Notes } else { '' }); Summary = $s.Summary }
    }
    Write-Csv $file @('Programme', 'No.', 'Title', 'Doctor', 'Season or series', 'First shown', 'Parts', 'Written by', 'Episodes missing', 'Own', 'On', 'Notes', 'What happens') @($rows)
    Set-Status "Saved $(@($rows).Count) stories to $file." 'Good'
}

function New-BackupZip([string]$Path) {
    Save-Checklist
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
    try {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $script:ChecklistPath, 'checklist.json')
        if (Test-Path -LiteralPath $script:SettingsPath) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $script:SettingsPath, 'settings.json') }
    } finally { $zip.Dispose() }
}

function Save-Backup {
    param([string]$Path)
    $file = Get-SavePath 'Save a backup' 'Backup (zip)|*.zip' "$script:AppName backup $((Get-Today).ToString('yyyy-MM-dd')).zip" $Path
    if (-not $file) { return }
    New-BackupZip $file
    Set-Status "Backup saved: $file." 'Good'
}

function Restore-Backup {
    param([string]$Path, [switch]$Yes)   # given: skip the open box (and, with -Yes, the question)
    $file = $Path
    if (-not $file) {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Restore a backup'; $dlg.Filter = 'Backup (zip)|*.zip'
        if (-not $dlg.ShowDialog($script:Window)) { return }
        $file = $dlg.FileName
    }
    $zip = $null
    try {
        $zip = [IO.Compression.ZipFile]::OpenRead($file)
        $entry = $zip.GetEntry('checklist.json')
        if (-not $entry) { [void](Show-AppMessage "That zip isn't a $script:AppName backup (it has no checklist.json)." 'Restore'); return }
        $sr = New-Object IO.StreamReader $entry.Open(); $json = $sr.ReadToEnd(); $sr.Close()
        try { $j = $json | ConvertFrom-Json } catch { [void](Show-AppMessage "That backup's checklist couldn't be read." 'Restore'); return }
        $owned = @($j.Marks.PSObject.Properties | Where-Object { $_.Value.Own -and $_.Name -notlike 'B:*' }).Count
        if (-not $Yes -and -not (Show-AppMessage "Put back the checklist in this backup ($owned stories owned, $(@($j.MyStories).Count) of your own stories)? What you have now is replaced, but it's saved first in the Backups folder, just in case." 'Restore' 'Restore' 'Cancel')) { return }
        if (-not (Test-Path -LiteralPath $script:BackupsDir)) { New-Item -ItemType Directory -Path $script:BackupsDir -Force | Out-Null }
        $before = Join-Path $script:BackupsDir "Before restore $((Get-Date).ToString('yyyy-MM-dd HHmmss')).zip"
        New-BackupZip $before
        [IO.File]::WriteAllText($script:ChecklistPath, $json, (New-Object Text.UTF8Encoding $false))
    } finally { if ($zip) { $zip.Dispose() } }
    Read-Checklist; Show-Stories
    Set-Status "Restored the checklist. What you had before is in $before." 'Good'
}
#endregion EXPORT

#region SCREEN
# ---------------------------------------------------------------------------
#  Main window
# ---------------------------------------------------------------------------
$mainXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1300" Height="820" MinWidth="1060" MinHeight="600" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" FontSize="14" Background="{Page}" Foreground="{Ink}">
  <Window.Resources>
STYLES
    <DataTemplate x:Key="RowTemplate">
      <DockPanel>
        <CheckBox x:Name="OwnTick" DockPanel.Dock="Left" Style="{StaticResource BigTick}" IsChecked="{Binding Own, Mode=OneWay}" VerticalAlignment="Center" Margin="0,0,12,0" ToolTip="I own it (Space)"/>
        <TextBlock DockPanel.Dock="Left" Text="{Binding No}" Foreground="{Soft}" FontSize="12" Width="38" VerticalAlignment="Center" TextAlignment="Right" Margin="0,0,12,0"/>
        <TextBlock DockPanel.Dock="Right" Text="{Binding OnText}" Foreground="{Accent}" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center" TextAlignment="Right" MinWidth="90" Margin="10,0,4,0"/>
        <TextBlock DockPanel.Dock="Right" Text="&#xE70B;" FontFamily="Segoe MDL2 Assets" Foreground="{Soft}" FontSize="13" VerticalAlignment="Center" Margin="8,0,0,0" Visibility="{Binding NoteShow}" ToolTip="{Binding Notes}"/>
        <Border DockPanel.Dock="Right" Visibility="{Binding MissShow}" ToolTip="{Binding MissTip}" VerticalAlignment="Center" CornerRadius="10" BorderThickness="1.5" BorderBrush="{Warn}" Padding="8,1,9,2" Margin="8,0,0,0">
          <TextBlock Text="{Binding MissText}" Foreground="{Warn}" FontSize="12" FontWeight="SemiBold"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock Text="{Binding Title}" FontWeight="SemiBold" FontSize="15" TextTrimming="CharacterEllipsis"/>
          <TextBlock Text="{Binding Info}" Foreground="{Soft}" FontSize="12" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
        </StackPanel>
      </DockPanel>
    </DataTemplate>
    <DataTemplate x:Key="DoctorTemplate">
      <StackPanel Margin="0,1,0,1">
        <DockPanel>
          <TextBlock DockPanel.Dock="Right" Text="{Binding Count}" Foreground="{Soft}" FontSize="12" VerticalAlignment="Bottom" Margin="8,0,0,1"/>
          <TextBlock Text="{Binding Name}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
        <TextBlock Text="{Binding Actor}" Foreground="{Soft}" FontSize="12" TextTrimming="CharacterEllipsis"/>
        <ProgressBar Value="{Binding Done, Mode=OneWay}" Maximum="1" Margin="0,5,0,1"/>
      </StackPanel>
    </DataTemplate>
  </Window.Resources>
  <DockPanel x:Name="Root">
    <Border DockPanel.Dock="Top" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,0,0,1" Padding="18,12">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnExport" Content="Export..." ToolTip="The checklist as a spreadsheet"/>
          <Button x:Name="BtnBackup" Content="Backup..." ToolTip="Save or restore your checklist"/>
          <Button x:Name="BtnAdd" Style="{StaticResource Accent}" Margin="0" ToolTip="An audio drama, book, documentary or anything not on the list (Ctrl+N)">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE710;" FontFamily="Segoe MDL2 Assets" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock Text="Add story"/></StackPanel>
          </Button>
        </StackPanel>
        <StackPanel Orientation="Horizontal">
          <Image x:Name="ImgLogo" Width="34" Height="34" Margin="0,0,12,0" RenderOptions.BitmapScalingMode="HighQuality"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="Doctor Who Story Checklist" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock x:Name="TxtSummary" Foreground="{Soft}" FontSize="12"/>
          </StackPanel>
        </StackPanel>
      </DockPanel>
    </Border>
    <Border DockPanel.Dock="Bottom" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="18,10">
      <DockPanel VerticalAlignment="Center">
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnSettings" Content="Settings" Style="{StaticResource Small}"/>
          <Button x:Name="BtnHelp" Content="Help" Style="{StaticResource Small}"/>
          <Button x:Name="BtnAbout" Content="About" Style="{StaticResource Small}" Margin="0"/>
        </StackPanel>
        <TextBlock x:Name="TxtStatus" VerticalAlignment="Center" TextWrapping="Wrap" Foreground="{Soft}" Margin="0,0,16,0"/>
      </DockPanel>
    </Border>
    <Grid Margin="16,14,16,14">
      <Grid.ColumnDefinitions><ColumnDefinition Width="250"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="400"/></Grid.ColumnDefinitions>

      <!-- Doctors -->
      <Border Style="{StaticResource Card}" Padding="6">
        <ListBox x:Name="LstDoctors" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ItemTemplate="{StaticResource DoctorTemplate}"/>
      </Border>

      <!-- The list -->
      <DockPanel Grid.Column="2">
        <ListBox x:Name="LstTabs" DockPanel.Dock="Top" BorderThickness="0" Background="Transparent" Margin="0,0,0,8" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
          <ListBox.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ListBox.ItemsPanel>
          <ListBox.ItemContainerStyle>
            <Style TargetType="ListBoxItem">
              <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="FontSize" Value="15"/>
              <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
                <Border x:Name="P" Background="Transparent" CornerRadius="6" Padding="10,5,10,3" Margin="0,0,4,4">
                  <StackPanel>
                    <ContentPresenter Margin="0,0,0,4"/>
                    <Border x:Name="U" Height="3" CornerRadius="2" Background="Transparent"/>
                  </StackPanel>
                </Border>
                <ControlTemplate.Triggers>
                  <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="P" Property="Background" Value="{Hover}"/></Trigger>
                  <Trigger Property="IsSelected" Value="True"><Setter Property="FontWeight" Value="SemiBold"/><Setter TargetName="U" Property="Background" Value="{Accent}"/><Setter TargetName="P" Property="Background" Value="{Card}"/></Trigger>
                </ControlTemplate.Triggers>
              </ControlTemplate></Setter.Value></Setter>
            </Style>
          </ListBox.ItemContainerStyle>
          <ListBox.ItemTemplate><DataTemplate>
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="{Binding Name}"/>
              <TextBlock Text="{Binding Count}" FontSize="12" FontWeight="Normal" Foreground="{Ink}" Opacity="0.7" VerticalAlignment="Center" Margin="6,1,0,0"/>
            </StackPanel>
          </DataTemplate></ListBox.ItemTemplate>
        </ListBox>
        <DockPanel DockPanel.Dock="Top" Margin="0,0,0,10">
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock Text="Sort" Foreground="{Soft}" VerticalAlignment="Center" Margin="12,0,8,0"/>
            <ComboBox x:Name="CmbSort" Width="170" Margin="0"/>
          </StackPanel>
          <Button x:Name="BtnClearFind" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" VerticalAlignment="Center" IsEnabled="False" ToolTip="Empty the find box"/>
          <Grid>
            <TextBox x:Name="TxtFind" Height="32" ToolTip="Show only stories with these words (title, writer, Doctor, season, summary and your notes)"/>
            <StackPanel x:Name="TxtFindHint" Orientation="Horizontal" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False">
              <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" FontSize="12" Foreground="{Soft}" VerticalAlignment="Center" Margin="0,1,8,0"/>
              <TextBlock Text="Find" Foreground="{Soft}" VerticalAlignment="Center"/>
            </StackPanel>
          </Grid>
        </DockPanel>
        <Border Style="{StaticResource Card}" Padding="8">
          <Grid>
            <StackPanel x:Name="EmptyPanel" Margin="12,10" Visibility="Collapsed">
              <TextBlock x:Name="TxtEmpty" Foreground="{Soft}" TextWrapping="Wrap"/>
              <StackPanel x:Name="EmptyButtons" Orientation="Horizontal" Margin="0,14,0,0">
                <Button x:Name="BtnEmptyAdd" Content="Add a story" Style="{StaticResource Accent}"/>
              </StackPanel>
            </StackPanel>
            <ListBox x:Name="LstStories" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                     ItemTemplate="{StaticResource RowTemplate}" VirtualizingPanel.IsVirtualizing="True" VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.ScrollUnit="Pixel">
              <ListBox.GroupStyle>
                <GroupStyle>
                  <GroupStyle.HeaderTemplate>
                    <DataTemplate>
                      <DockPanel Margin="10,14,10,6">
                        <TextBlock DockPanel.Dock="Right" Foreground="{Soft}" FontSize="12" VerticalAlignment="Bottom">
                          <TextBlock.Style><Style TargetType="TextBlock">
                            <Setter Property="Text" Value="{Binding ItemCount, StringFormat={}{0} stories}"/>
                            <Style.Triggers>
                              <DataTrigger Binding="{Binding ItemCount}" Value="1"><Setter Property="Text" Value="1 story"/></DataTrigger>
                              <DataTrigger Binding="{Binding Items[0].Story.IsSet}" Value="True"><Setter Property="Text" Value="{Binding ItemCount, StringFormat={}{0} sets}"/></DataTrigger>
                              <MultiDataTrigger><MultiDataTrigger.Conditions><Condition Binding="{Binding Items[0].Story.IsSet}" Value="True"/><Condition Binding="{Binding ItemCount}" Value="1"/></MultiDataTrigger.Conditions><Setter Property="Text" Value="1 set"/></MultiDataTrigger>
                            </Style.Triggers>
                          </Style></TextBlock.Style>
                        </TextBlock>
                        <TextBlock Text="{Binding Name}" Foreground="{Accent}" FontWeight="SemiBold" FontSize="13"/>
                      </DockPanel>
                    </DataTemplate>
                  </GroupStyle.HeaderTemplate>
                </GroupStyle>
              </ListBox.GroupStyle>
            </ListBox>
          </Grid>
        </Border>
      </DockPanel>

      <!-- Details -->
      <Border Grid.Column="4" Style="{StaticResource Card}">
        <Grid Margin="18,14,8,14">
          <TextBlock x:Name="TxtPick" Text="Pick a story to see who wrote it, when it was first shown, and what you own it on." Foreground="{Soft}" TextWrapping="Wrap" Margin="0,0,10,0"/>
          <ScrollViewer x:Name="DetailPanel" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
            <StackPanel Margin="0,0,10,0">
              <TextBlock x:Name="DtHead" Foreground="{Accent}" FontSize="12" FontWeight="SemiBold"/>
              <TextBlock x:Name="DtTitle" FontSize="21" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,2,0,0"/>
              <TextBlock x:Name="DtDoctor" Foreground="{Soft}" TextWrapping="Wrap" Margin="0,2,0,0"/>
              <TextBlock x:Name="DtSummary" TextWrapping="Wrap" TextTrimming="WordEllipsis" LineHeight="20" LineStackingStrategy="BlockLineHeight" MaxHeight="60" FontSize="13.5" Margin="0,10,0,0" Cursor="Hand"/>
              <TextBlock x:Name="DtFacts" TextWrapping="Wrap" LineHeight="21" Margin="0,10,0,0"/>
              <Border x:Name="DtMissBox" CornerRadius="8" BorderBrush="{Warn}" BorderThickness="1.5" Padding="12,9" Margin="0,12,0,0">
                <TextBlock x:Name="DtMiss" TextWrapping="Wrap" LineHeight="20"/>
              </Border>
              <WrapPanel x:Name="MineButtons" Margin="0,12,0,0">
                <Button x:Name="BtnEdit" Content="Change..." Style="{StaticResource Small}" Margin="0,0,6,6" ToolTip="Change this story's details"/>
                <Button x:Name="BtnRemove" Content="Remove" Style="{StaticResource Small}" Margin="0,0,6,6" ToolTip="Take this story off your list"/>
              </WrapPanel>

              <TextBlock Text="My checklist" Style="{StaticResource Section}"/>
              <Border CornerRadius="8" Background="{Band}" Padding="12,4,12,12">
                <StackPanel>
                  <CheckBox x:Name="DtOwnIt" Content="I own it" FontWeight="SemiBold"/>
                  <TextBlock Text="On" Foreground="{Soft}" Margin="0,12,0,0"/>
                  <WrapPanel x:Name="DtOwn"/>
                </StackPanel>
              </Border>
              <TextBlock Text="Notes" Style="{StaticResource Section}"/>
              <TextBox x:Name="DtNotes" MinHeight="90" TextWrapping="Wrap" AcceptsReturn="True" VerticalContentAlignment="Top" Padding="8,6" VerticalScrollBarVisibility="Auto" MaxHeight="220"/>
            </StackPanel>
          </ScrollViewer>
        </Grid>
      </Border>
    </Grid>
  </DockPanel>
</Window>
'@

function Set-Status([string]$Text, [string]$Tone = 'Soft') {
    $ui = $script:UI
    if (-not $ui) { return }
    $ui.TxtStatus.Text = $Text
    $ui.TxtStatus.Foreground = Get-Brush $Tone
}

function Invoke-Safely([scriptblock]$Action) {
    try { & $Action }
    catch {
        Write-AppLog "Error: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"
        [void](Show-AppMessage "Something went wrong:`n`n$($_.Exception.Message)")
    }
}

function New-Row($Story) {
    <# What one line of the list shows. #>
    $m = Find-Mark $Story.Id
    $info = New-Object System.Collections.ArrayList
    if ($Story.IsSet) {
        [void]$info.Add(($Story.Formats -join ' or '))
        if ($Story.Year) { [void]$info.Add("$($Story.Year)") }
        $n = $Story.StoryIds.Count
        [void]$info.Add($(if ($n -eq 1) { '1 story' } else { "$n stories" }))
        $own = Get-SetOwnCount $Story
        [void]$info.Add($(if ($own -eq $n) { 'you own them all' } elseif ($own) { "you own $own" } else { 'you own none yet' }))
    } elseif ($Story.Mine) {
        if ($Story.Range) { [void]$info.Add($Story.Range) }
        if ($Story.DoctorNo) { [void]$info.Add((Get-DoctorName $Story.DoctorNo)) }
        if ($Story.Year) { [void]$info.Add("$($Story.Year)") }
    } else {
        [void]$info.Add($(if ($Story.DoctorNo) { Get-DoctorName $Story.DoctorNo } else { $Story.Show }))
        if ($Story.Year) { [void]$info.Add("$($Story.Year)") }
        if ($Story.Parts -gt 1 -or ($Story.Era -eq 'Classic' -and $Story.Parts)) { [void]$info.Add($(if ($Story.Parts -eq 1) { '1 part' } else { "$($Story.Parts) parts" })) }
        if ($Story.Special -and $Story.Era -ne 'Film') { [void]$info.Add('Special') }
    }
    if ($Story.Writer) { [void]$info.Add($Story.Writer) }
    $showMiss = ($Story.Missing -gt 0 -and $script:Settings.Missing -ne 'False')
    $missText = if (-not $showMiss) { '' } elseif ($Story.Missing -ge $Story.Parts) { 'All missing' } else { "$($Story.Missing) of $($Story.Parts) missing" }
    if ($showMiss -and $Story.Animated) { $missText += ' · animated' }
    $missTip = if ($showMiss) { "$($Story.Missing) of $($Story.Parts) episodes missing from the BBC archive" + $(if ($Story.Animated) { ". Animated in $($Story.Animated)." } else { '.' }) } else { $null }
    if ($Story.Title -eq 'Shada' -and $script:Settings.Missing -ne 'False') { $showMiss = $true; $missText = 'Unfinished · animated'; $missTip = $Story.Note }
    return [pscustomobject]@{
        Story = $Story; Id = $Story.Id; No = $Story.No; Title = $Story.Title; Info = ($info -join '  ·  '); Group = $Story.Group
        Own = [bool]($m -and $m.Own); OnText = $(if ($m) { $m.On -join ' · ' } else { '' })
        Notes = $(if ($m -and $m.Notes) { $m.Notes } else { $null }); NoteShow = $(if ($m -and $m.Notes) { 'Visible' } else { 'Collapsed' })
        MissShow = $(if ($showMiss) { 'Visible' } else { 'Collapsed' }); MissText = $missText; MissTip = $missTip
    }
}

function Test-InTab($Story, [string]$Tab) {
    switch ($Tab) {
        'Own'     { return (Test-Own $Story) }
        'ToGet'   { return -not (Test-Own $Story) }
        'Missing' { return ($Story.Missing -gt 0) }
        'Mine'    { return $Story.Mine }
        default   { return $true }
    }
}

function Test-InPanel($Story, [string]$Key) {
    <# The list on the left: every story, one Doctor (D4), one spin-off (S:K9 and Company) or my stories. #>
    if ($Key -eq 'All') { return $true }
    if ($Key -eq 'Sets') { return $Story.IsSet }
    if ($Story.IsSet) { return $false }
    if ($Key -eq 'Mine') { return $Story.Mine }
    if ($Key -match '^D(\d+)$') { return ($Story.DoctorNo -eq [int]$Matches[1]) }
    if ($Key -match '^S:(.+)$') { return (-not $Story.Mine -and $Story.Show -eq $Matches[1]) }
    return $true
}

function Get-FindText($Story) {
    $m = Find-Mark $Story.Id
    if ($Story.IsSet) { return (@($Story.Title, $Story.Kind, ($Story.Formats -join ' '), "$($Story.Year)", $(if ($m) { $m.Notes } else { '' })) + @(Get-SetStories $Story | ForEach-Object { $_.Title }) -join ' ') }
    return (@($Story.No, $Story.Title, $Story.Writer, (Get-DoctorName $Story.DoctorNo), $(if ($Story.DoctorNo) { $script:Doctors[$Story.DoctorNo - 1].Actor } else { '' }),
            $Story.Show, $Story.Season, $Story.Kind, $Story.Range, "$($Story.Year)", $Story.Summary, $(if ($m) { $m.Notes } else { '' })) -join ' ')
}

function Get-ShownStories {
    <# The stories for the tab, the left-hand list and the find words, in the chosen order. #>
    $words = @($script:UI.TxtFind.Text -split '\s+' | Where-Object { $_ })
    $source = if ($script:Panel -eq 'Sets') { @($script:Sets.ToArray()) } else { Get-AllStories }
    $list = foreach ($s in $source) {
        if (-not (Test-InPanel $s $script:Panel)) { continue }
        if (-not (Test-InTab $s $script:Tab)) { continue }
        if ($words.Count -and -not (Test-Words (Get-FindText $s) $words)) { continue }
        $s
    }
    if ($script:Settings.Sort -eq 'Title') { return @($list | Sort-Object { $_.Title -replace '^(The|A|An) ', '' }, Order) }
    return @($list | Sort-Object Order)
}

function New-PanelItem([string]$Key, [string]$Name, [string]$Sub, [object[]]$Set) {
    $own = @($Set | Where-Object { Test-Own $_ }).Count
    return [pscustomobject]@{ Key = $Key; Name = $Name; Actor = $Sub; Count = "$own / $(@($Set).Count)"; Done = $(if (@($Set).Count) { $own / @($Set).Count } else { 0 }) }
}

function Update-Doctors {
    <# The list on the left: everything, each Doctor, each spin-off and my stories, with how many you own. #>
    $all = Get-AllStories
    $items = New-Object System.Collections.ArrayList
    [void]$items.Add((New-PanelItem 'All' 'Every story' 'Doctor Who and K9 and Company' $all))
    foreach ($d in $script:Doctors) { [void]$items.Add((New-PanelItem "D$($d.N)" "$($d.Name) Doctor" $d.Actor @($all | Where-Object { $_.DoctorNo -eq $d.N }))) }
    foreach ($sh in ($script:Shows | Select-Object -Skip 1)) {
        $set = @($script:Stories.ToArray() | Where-Object { $_.Show -eq $sh })
        $years = @($set | Where-Object { $_.Year } | ForEach-Object { $_.Year } | Sort-Object)
        $span = if (-not $years.Count) { 'Spin-off' } elseif ($years[0] -eq $years[-1]) { "Spin-off, $($years[0])" } else { "Spin-off, $($years[0])–$($years[-1])" }
        [void]$items.Add((New-PanelItem "S:$sh" $sh $span $set))
    }
    if ($script:Sets.Count) { [void]$items.Add((New-PanelItem 'Sets' 'Box sets' 'DVD and Blu-ray sets you own' @($script:Sets.ToArray()))) }
    if ($script:Mine.Count) { [void]$items.Add((New-PanelItem 'Mine' 'My stories' 'The ones you added' @($script:Mine.ToArray()))) }
    elseif ($script:Panel -eq 'Mine') { $script:Panel = 'All' }
    $script:DoctorsLoading = $true
    $script:UI.LstDoctors.ItemsSource = $items
    $script:UI.LstDoctors.SelectedItem = @($items | Where-Object { $_.Key -eq $script:Panel })[0]
    $script:DoctorsLoading = $false

    $dw = @($script:Stories.ToArray() | Where-Object { $_.Show -eq 'Doctor Who' })
    $ownDw = @($dw | Where-Object { Test-Own $_ }).Count
    $ownAll = @($all | Where-Object { Test-Own $_ }).Count
    $pc = if ($dw.Count) { [Math]::Floor(100 * $ownDw / $dw.Count) } else { 0 }
    $script:UI.TxtSummary.Text = "You own $ownDw of $($dw.Count) Doctor Who stories ($pc%)  ·  $ownAll of $($all.Count) with K9 and Company" + $(if ($script:Mine.Count) { ' and your own' } else { '' })
}

function Update-Tabs {
    $base = if ($script:Panel -eq 'Sets') { @($script:Sets.ToArray()) } else { @(Get-AllStories | Where-Object { Test-InPanel $_ $script:Panel }) }
    if ($script:Panel -eq 'Sets' -and $script:Tab -in 'Missing', 'Mine') { $script:Tab = 'All' }
    $tabs = @(@{ Key = 'All'; Name = 'Everything' }, @{ Key = 'Own'; Name = 'Own' }, @{ Key = 'ToGet'; Name = 'Still to get' },
              @{ Key = 'Missing'; Name = 'Missing episodes' }, @{ Key = 'Mine'; Name = 'My stories' })
    $items = foreach ($t in $tabs) {
        $n = @($base | Where-Object { Test-InTab $_ $t.Key }).Count
        if ($script:Panel -eq 'Sets' -and $t.Key -in 'Missing', 'Mine') { continue }
        if ($t.Key -eq 'Mine' -and -not $n -and $script:Tab -ne 'Mine') { continue }
        if ($t.Key -eq 'Missing' -and -not $n -and $script:Tab -ne 'Missing') { continue }
        [pscustomobject]@{ Key = $t.Key; Name = $t.Name; Count = "$n" }
    }
    $items = @($items)
    if (-not @($items | Where-Object { $_.Key -eq $script:Tab }).Count) { $script:Tab = 'All' }
    $script:TabsLoading = $true
    $script:UI.LstTabs.ItemsSource = $items
    $script:UI.LstTabs.SelectedItem = @($items | Where-Object { $_.Key -eq $script:Tab })[0]
    $script:TabsLoading = $false
}

function Show-Stories {
    <# Fills the list. -Keep keeps the picked story (and scrolls back to it). #>
    param([switch]$Keep)
    $ui = $script:UI
    $keepId = if ($Keep -and $ui.LstStories.SelectedItem) { $ui.LstStories.SelectedItem.Id } else { $null }
    Update-Doctors
    Update-Tabs
    $rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
    foreach ($s in (Get-ShownStories)) { $rows.Add((New-Row $s)) }
    $script:Rows = $rows
    $script:Loading = $true
    $view = [Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    if ($script:Settings.Sort -ne 'Title') { $view.GroupDescriptions.Add((New-Object Windows.Data.PropertyGroupDescription 'Group')) }
    $ui.LstStories.ItemsSource = $view
    $script:Loading = $false
    $has = $rows.Count -gt 0
    $ui.LstStories.Visibility = if ($has) { 'Visible' } else { 'Collapsed' }
    $ui.EmptyPanel.Visibility = if ($has) { 'Collapsed' } else { 'Visible' }
    $ui.EmptyButtons.Visibility = if ($script:Tab -eq 'Mine' -or $script:Panel -eq 'Mine') { 'Visible' } else { 'Collapsed' }
    $ui.TxtEmpty.Text = if ($ui.TxtFind.Text.Trim()) { 'No stories here have all of those words. Clear the find box to see them all.' } else {
        switch ($script:Tab) {
            'Own' { if ($script:Panel -eq 'Sets') { 'No box sets ticked yet. Click the round tick at the start of a row when you own a set.' } else { 'Nothing ticked here yet. Click the round tick at the start of a row when you own a story.' } }
            'ToGet' { 'You own every one of these. Well done!' }
            'Mine' { 'No stories of your own yet. Add story puts in anything that isn''t on the list.' }
            default { 'No stories here.' }
        }
    }
    if ($keepId) {
        $r = @($rows | Where-Object { $_.Id -eq $keepId })[0]
        if ($r) { $ui.LstStories.SelectedItem = $r; $ui.LstStories.ScrollIntoView($r) }
    }
    Show-Detail
}

function Update-Row($Story) {
    <# After a change: redraw that story's row in place (the list doesn't jump), the left-hand list and the tab counts. #>
    $ui = $script:UI
    for ($i = 0; $i -lt $script:Rows.Count; $i++) {
        if ($script:Rows[$i].Id -ne $Story.Id) { continue }
        $wasPicked = ($ui.LstStories.SelectedItem -and $ui.LstStories.SelectedItem.Id -eq $Story.Id)
        $new = New-Row $Story
        $script:Loading = $true
        $script:Rows[$i] = $new
        if ($wasPicked) { $ui.LstStories.SelectedItem = $new }
        $script:Loading = $false
        break
    }
    Update-Doctors
    Update-Tabs
}

function Get-SelectedStory { $r = $script:UI.LstStories.SelectedItem; if ($r) { return $r.Story } else { return $null } }

function Show-Detail {
    $ui = $script:UI
    $s = Get-SelectedStory
    if (-not $s) { $ui.DetailPanel.Visibility = 'Collapsed'; $ui.TxtPick.Visibility = 'Visible'; return }
    $ui.DetailPanel.Visibility = 'Visible'; $ui.TxtPick.Visibility = 'Collapsed'
    $m = Find-Mark $s.Id
    $script:DetailLoading = $true
    try {
        $ui.DtTitle.Text = $s.Title
        $facts = @()
        if ($s.IsSet) {
            $ui.DtHead.Text = "Box set  ·  $($s.Kind)"
            $ui.DtDoctor.Text = (@(($s.Formats -join ' and '), $(if ($s.Year) { "first out in $($s.Year)" } else { '' })) | Where-Object { $_ }) -join ', '
            $inSet = Get-SetStories $s
            $own = @($inSet | Where-Object { Test-Own $_ }).Count
            $facts += $(if ($inSet.Count -eq 1) { 'The story in it' } else { "The $($inSet.Count) stories in it (you own $own)" }) + ':'
            foreach ($st in $inSet) { $facts += $(if (Test-Own $st) { [string][char]0x2713 + '  ' } else { [string][char]0x00B7 + '   ' }) + $st.Title + $(if ($st.DoctorNo) { "  ($(Get-DoctorName $st.DoctorNo))" } else { "  ($($st.Show))" }) }
            $ui.MineButtons.Visibility = 'Collapsed'
        } elseif ($s.Mine) {
            $ui.DtHead.Text = (@('My story', $s.Kind, $(if ($s.No) { "No. $($s.No)" } else { '' })) | Where-Object { $_ }) -join '  ·  '
            $ui.DtDoctor.Text = if ($s.DoctorNo) { "$(Get-DoctorName $s.DoctorNo) ($($script:Doctors[$s.DoctorNo - 1].Actor))" } else { '' }
            if ($s.Range) { $facts += "Range or series: $($s.Range)" }
            if ($s.Year) { $facts += "Year: $($s.Year)" }
            $ui.MineButtons.Visibility = 'Visible'
        } else {
            $ui.DtHead.Text = if ($s.Era -eq 'Film') { 'Story 156  ·  The 1996 TV film' }
                              elseif ($s.Show -eq 'K9 and Company') { 'Spin-off  ·  Christmas special' }
                              elseif ($s.Show -ne 'Doctor Who') { "Spin-off  ·  $($s.Season)" + $(if ($s.No) { "  ·  Story $($s.No)" } else { '' }) + $(if ($s.Special) { '  ·  Special' } else { '' }) }
                              else { "Story $($s.No)  ·  $($s.Season)" + $(if ($s.Special -and $s.Season -notmatch '^Specials') { '  ·  Special' } else { '' }) }
            $ui.DtDoctor.Text = if ($s.DoctorNo) { "$(Get-DoctorName $s.DoctorNo) ($($script:Doctors[$s.DoctorNo - 1].Actor))" } else { $s.Show }
            if ($s.Aired) { $facts += 'First shown ' + [datetime]::ParseExact($s.Aired, 'yyyy-MM-dd', $script:Inv).ToString('dddd d MMMM yyyy', $script:UK) }
            elseif ($s.Year -and $s.Title -ne 'Shada') { $facts += "First shown in $($s.Year)" }
            if ($s.Parts -gt 1) { $facts += "$($s.Parts) parts" } elseif ($s.Era -eq 'Classic' -and $s.Parts -eq 1) { $facts += 'One part' }
            $ui.MineButtons.Visibility = 'Collapsed'
        }
        if ($s.Writer) { $facts += "Written by $($s.Writer)" }
        $sets = @($script:InSets[$s.Id])
        if (-not $s.IsSet -and $sets.Count -and $sets[0]) { $facts += 'In box sets: ' + (@($sets | ForEach-Object { $_.Title + $(if (Test-Own $_) { ' (you own it)' } else { '' }) }) -join '; ') }
        $ui.DtSummary.Text = $s.Summary
        $ui.DtSummary.ToolTip = if ($s.Summary) { 'Click to read more about this story' } else { $null }
        $ui.DtSummary.Visibility = if ($s.Summary) { 'Visible' } else { 'Collapsed' }
        $ui.DtFacts.Foreground = Get-Brush $(if ($s.Summary) { 'Soft' } else { 'Ink' })
        $ui.DtFacts.Text = $facts -join "`n"
        $miss = ''
        if ($s.Missing) {
            $miss = if ($s.Missing -ge $s.Parts) { $(if ($s.Parts -eq 1) { 'This episode is missing from the BBC archive.' } else { "All $($s.Parts) episodes are missing from the BBC archive." }) }
                    else { "$($s.Missing) of the $($s.Parts) episodes are missing from the BBC archive (episode$(if ($s.MissingWhich -match '[-,]') { 's' }) $($s.MissingWhich))." }
            $miss += if ($s.Animated) { " The missing episodes were made as animation in $($s.Animated), so you can watch the whole story." } else { ' The soundtrack survives, so it can still be heard.' }
        }
        if ($s.Note) { $miss = (@($miss, $s.Note) | Where-Object { $_ }) -join "`n" }
        $ui.DtMiss.Text = $miss
        $ui.DtMissBox.Visibility = if ($miss) { 'Visible' } else { 'Collapsed' }
        $ui.DtMissBox.BorderBrush = Get-Brush $(if ($s.Missing) { 'Warn' } else { 'Line' })

        $ui.DtOwnIt.IsChecked = [bool]($m -and $m.Own)
        $ui.DtOwnIt.Content = if ($s.IsSet) { 'I own this set' } else { 'I own it' }
        foreach ($cb in $ui.DtOwn.Children) {
            $cb.IsChecked = [bool]($m -and ($m.On -contains [string]$cb.Content))
            $cb.Visibility = if (-not $s.IsSet -or $s.Formats -contains [string]$cb.Content) { 'Visible' } else { 'Collapsed' }
        }
        $ui.DtNotes.Text = if ($m) { $m.Notes } else { '' }
        $script:NotesFor = $s.Id
    } finally { $script:DetailLoading = $false }
}

function Set-Own($Story, [bool]$Own) {
    <# The round tick (or I own it). Taking it off also takes off what it's on. #>
    $m = Get-Mark $Story.Id
    $m.Own = $Own
    if (-not $Own) { $m.On = @() }
    if ($Story.IsSet) {
        if ($Own -and -not $m.On.Count -and $Story.Formats.Count -eq 1) { $m.On = @($Story.Formats) }
        if ($Own) { Set-SetStories $Story }
        Save-Checklist
        Update-Row $Story
        if ((Get-SelectedStory) -and (Get-SelectedStory).Id -eq $Story.Id) { Show-Detail }
        if ($Own) { Set-Status "You own $($Story.Title), so its $($Story.StoryIds.Count) stories are ticked too." 'Good' }
        else { Set-Status "$($Story.Title): tick taken off. Its stories stay ticked." }
        return
    }
    Save-Checklist
    Update-Row $Story
    if ((Get-SelectedStory) -and (Get-SelectedStory).Id -eq $Story.Id) { Show-Detail }
    $left = @($script:Stories.ToArray() | Where-Object { $_.Show -eq 'Doctor Who' -and -not (Test-Own $_) }).Count
    if ($Own) { Set-Status ("You own $($Story.Title)." + $(if ($Story.Show -eq 'Doctor Who' -and $left -eq 0) { " That's every Doctor Who story on the list!" } else { '' })) 'Good' }
    else { Set-Status "$($Story.Title): tick taken off." }
}

function Set-SetStories($Set) {
    <# A set you own: tick each story in it as owned, on what the set is on. #>
    $sm = Find-Mark $Set.Id
    foreach ($id in $Set.StoryIds) {
        $m = Get-Mark $id
        $m.Own = $true
        if ($sm) { $m.On = @($script:Formats | Where-Object { $m.On -contains $_ -or $sm.On -contains $_ }) }
    }
}

function Set-Format([string]$Format, [bool]$On) {
    <# One of the On tick boxes. Ticking one ticks I own it too. #>
    if ($script:DetailLoading) { return }
    $s = Get-SelectedStory
    if (-not $s) { return }
    $m = Get-Mark $s.Id
    $m.On = @($script:Formats | Where-Object { ($_ -ne $Format -and $m.On -contains $_) -or ($_ -eq $Format -and $On) })
    if ($On) { $m.Own = $true }
    if ($s.IsSet -and $m.Own) { Set-SetStories $s }
    Save-Checklist
    Update-Row $s
    if ($s.IsSet) { Show-Detail }
    $script:DetailLoading = $true; $script:UI.DtOwnIt.IsChecked = $m.Own; $script:DetailLoading = $false
    if ($On) { Set-Status "You own $($s.Title) on $Format." 'Good' } else { Set-Status "$($s.Title): $Format taken off." }
}

function Save-Notes {
    <# Notes are saved as you type (a moment after you stop) and when you pick another story. #>
    if ($script:NotesTimer) { $script:NotesTimer.Stop() }
    if (-not $script:NotesFor -or $script:DetailLoading) { return }
    $text = $script:UI.DtNotes.Text
    $m = Find-Mark $script:NotesFor
    if ((-not $m -and -not $text) -or ($m -and $m.Notes -eq $text)) { return }
    $m = Get-Mark $script:NotesFor
    $m.Notes = $text
    Save-Checklist
    $st = @(Get-AllStories | Where-Object { $_.Id -eq $script:NotesFor })[0]
    if ($st) { $keep = $script:NotesFor; Update-Row $st; $script:NotesFor = $keep }
}

function Add-MyStory {
    $s = Show-EditMyStory
    if (-not $s) { return }
    $script:Mine.Add($s); Set-MyOrder
    Save-Checklist
    $script:Tab = 'Mine'; $script:Panel = 'All'
    $script:UI.TxtFind.Text = ''
    Show-Stories
    $r = @($script:Rows | Where-Object { $_.Id -eq $s.Id })[0]
    if ($r) { $script:UI.LstStories.SelectedItem = $r; $script:UI.LstStories.ScrollIntoView($r) }
    Set-Status "Added $($s.Title)." 'Good'
}

function Edit-MyStory {
    $s = Get-SelectedStory
    if (-not $s -or -not $s.Mine) { return }
    if (-not (Show-EditMyStory $s)) { return }
    Set-MyOrder
    Save-Checklist
    Show-Stories -Keep
    Set-Status "Saved $($s.Title)." 'Good'
}

function Remove-MyStory {
    $s = Get-SelectedStory
    if (-not $s -or -not $s.Mine) { return }
    if (-not (Show-AppMessage "Take $($s.Title) off your list, with its ticks and notes?" 'Remove' 'Remove' 'Cancel')) { return }
    [void]$script:Mine.Remove($s)
    $script:Marks.Remove($s.Id)
    Save-Checklist
    Show-Stories
    Set-Status "Removed $($s.Title)."
}

function New-MenuResource([Windows.FrameworkElement]$Anchor) {
    <# A pop-up isn't inside the window, so it gets the window's styles this way. #>
    $rd = New-Object Windows.ResourceDictionary
    $win = [Windows.Window]::GetWindow($Anchor)
    if ($win) { $rd.MergedDictionaries.Add($win.Resources) }
    return $rd
}

function Show-MenuOn([Windows.Controls.Button]$Button, [object[]]$Items) {
    <# A small menu under a button: pairs of 'Text', { action }. #>
    $menu = New-Object Windows.Controls.ContextMenu
    $menu.Resources = New-MenuResource $Button
    for ($n = 0; $n -lt $Items.Count; $n += 2) {
        $mi = New-Object Windows.Controls.MenuItem; $mi.Header = $Items[$n]; $mi.Tag = $Items[$n + 1]
        $mi.Add_Click({ $a = $this.Tag; Invoke-Safely { & $a } })
        [void]$menu.Items.Add($mi)
    }
    $menu.PlacementTarget = $Button; $menu.Placement = 'Bottom'
    $menu.IsOpen = $true
}
#endregion SCREEN


# ---------------------------------------------------------------------------
#  Start
# ---------------------------------------------------------------------------
$script:StartLook = $script:Settings.Look
$script:Tab = 'All'
$script:Panel = 'All'
try {
    Read-Stories
    Read-Sets
    Read-Checklist
    $window = New-XamlWindow $mainXaml
    $script:Window = $window
    $window.Title = "$script:AppName v$script:AppVersion"   # name and version, so the title bar always shows which build is running
    $area = [Windows.SystemParameters]::WorkArea
    $window.Width  = [Math]::Min($area.Width, [Math]::Max(1300, $area.Width * 0.72))
    $window.Height = [Math]::Min($area.Height, [Math]::Max(820, $area.Height * 0.82))
    $saved = @("$($script:Settings.Window)" -split ',' | Where-Object { $_ -ne '' })
    if ($saved.Count -ge 4) {
        $l = [double]$saved[0]; $tp = [double]$saved[1]; $wd = [double]$saved[2]; $ht = [double]$saved[3]
        $vs = [Windows.SystemParameters]::VirtualScreenWidth; $vh = [Windows.SystemParameters]::VirtualScreenHeight
        $vl = [Windows.SystemParameters]::VirtualScreenLeft; $vt = [Windows.SystemParameters]::VirtualScreenTop
        if ($wd -ge 900 -and $ht -ge 500 -and $l -ge $vl - 50 -and $tp -ge $vt - 50 -and $l + 200 -le $vl + $vs -and $tp + 100 -le $vt + $vh) {
            $window.WindowStartupLocation = 'Manual'; $window.Left = $l; $window.Top = $tp; $window.Width = $wd; $window.Height = $ht
            if ($saved.Count -ge 5 -and $saved[4] -eq '1') { $window.WindowState = 'Maximized' }
        }
    }
    $zoom = [Math]::Max(1.0, [Math]::Min(1.3, $area.Width / 1900.0))
    if ($zoom -gt 1.01) { $window.FindName('Root').LayoutTransform = New-Object Windows.Media.ScaleTransform $zoom, $zoom }
    if ($script:AppIcon) { $window.Icon = $script:AppIcon }
    $ui = @{}
    foreach ($n in 'ImgLogo', 'TxtSummary', 'BtnExport', 'BtnBackup', 'BtnAdd', 'BtnSettings', 'BtnHelp', 'BtnAbout', 'TxtStatus', 'LstDoctors', 'LstTabs', 'CmbSort',
                   'BtnClearFind', 'TxtFind', 'TxtFindHint', 'EmptyPanel', 'TxtEmpty', 'EmptyButtons', 'BtnEmptyAdd', 'LstStories', 'TxtPick', 'DetailPanel',
                   'DtHead', 'DtTitle', 'DtDoctor', 'DtSummary', 'DtFacts', 'DtMissBox', 'DtMiss', 'MineButtons', 'BtnEdit', 'BtnRemove',
                   'DtOwnIt', 'DtOwn', 'DtNotes') { $ui[$n] = $window.FindName($n) }
    $script:UI = $ui
    $ui.ImgLogo.Source = Get-AssetImage 'Doctor-Who-Story-Checklist.png'

    # The On tick boxes
    foreach ($fmt in $script:Formats) {
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Content = $fmt; $cb.Margin = '0,6,22,0'; $cb.Style = $window.FindResource([Windows.Controls.CheckBox])
        $cb.Add_Click({ $fmt = [string]$this.Content; $on = [bool]$this.IsChecked; Invoke-Safely { Set-Format $fmt $on } })
        [void]$ui.DtOwn.Children.Add($cb)
    }

    foreach ($o in @(@{ K = 'Broadcast'; T = 'Broadcast order' }, @{ K = 'Title'; T = 'A to Z' })) {
        $ci = New-Object Windows.Controls.ComboBoxItem; $ci.Content = $o.T; $ci.Tag = $o.K; [void]$ui.CmbSort.Items.Add($ci)
        if ($script:Settings.Sort -eq $o.K) { $ui.CmbSort.SelectedItem = $ci }
    }
    if (-not $ui.CmbSort.SelectedItem) { $ui.CmbSort.SelectedIndex = 0 }

    $ui.BtnSettings.Add_Click({ Invoke-Safely { Show-Settings } })
    $ui.BtnHelp.Add_Click({ Show-Help })
    $ui.BtnAbout.Add_Click({ Show-About -Owner $window })
    $ui.BtnAdd.Add_Click({ Invoke-Safely { Add-MyStory } })
    $ui.BtnEmptyAdd.Add_Click({ Invoke-Safely { Add-MyStory } })
    $ui.BtnExport.Add_Click({ Show-MenuOn $ui.BtnExport @('The whole list with my ticks (spreadsheet)...', { Export-ChecklistCsv }, 'Only the stories I own (spreadsheet)...', { Export-ChecklistCsv -Which Own }) })
    $ui.BtnBackup.Add_Click({ Show-MenuOn $ui.BtnBackup @('Save a backup (zip)...', { Save-Backup }, 'Restore a backup...', { Restore-Backup }) })
    $ui.LstTabs.Add_SelectionChanged({ if ($script:TabsLoading -or -not $ui.LstTabs.SelectedItem) { return }; $script:Tab = $ui.LstTabs.SelectedItem.Key; Invoke-Safely { Save-Notes; Show-Stories } })
    $ui.LstDoctors.Add_SelectionChanged({ if ($script:DoctorsLoading -or -not $ui.LstDoctors.SelectedItem) { return }; $script:Panel = $ui.LstDoctors.SelectedItem.Key; Invoke-Safely { Save-Notes; Show-Stories } })
    $ui.CmbSort.Add_SelectionChanged({ if ($script:UI -and $ui.CmbSort.SelectedItem) { $script:Settings.Sort = [string]$ui.CmbSort.SelectedItem.Tag; Invoke-Safely { Save-Notes; Show-Stories -Keep } } })
    $ui.BtnClearFind.Add_Click({ $ui.TxtFind.Text = ''; $ui.TxtFind.Focus() | Out-Null })
    $ui.TxtFind.Add_TextChanged({ $ui.BtnClearFind.IsEnabled = [bool]$ui.TxtFind.Text; $ui.TxtFindHint.Visibility = if ($ui.TxtFind.Text) { 'Collapsed' } else { 'Visible' }; Invoke-Safely { Save-Notes; Show-Stories } })
    $ui.LstStories.Add_SelectionChanged({ if (-not $script:Loading) { Invoke-Safely { Save-Notes; Show-Detail } } })
    $ui.LstStories.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
            param($s, $e)
            $cb = $e.OriginalSource
            if ($cb -is [Windows.Controls.CheckBox] -and $cb.Name -eq 'OwnTick' -and $cb.DataContext) {
                $e.Handled = $true
                $row = $cb.DataContext
                Invoke-Safely { Set-Own $row.Story ([bool]$cb.IsChecked) }
            }
        })
    $ui.LstStories.Add_KeyDown({
            param($s, $e)
            if ($e.Key -eq 'Space' -and $ui.LstStories.SelectedItem) { $e.Handled = $true; $r = $ui.LstStories.SelectedItem; Invoke-Safely { Set-Own $r.Story (-not $r.Own) } }
            elseif ($e.Key -eq 'Delete' -and (Get-SelectedStory) -and (Get-SelectedStory).Mine) { $e.Handled = $true; Invoke-Safely { Remove-MyStory } }
        })
    $ui.LstStories.Add_MouseDoubleClick({ if ((Get-SelectedStory) -and (Get-SelectedStory).Mine) { Invoke-Safely { Edit-MyStory } } })
    $ui.BtnEdit.Add_Click({ Invoke-Safely { Edit-MyStory } })
    $ui.DtSummary.Add_MouseLeftButtonUp({ Invoke-Safely { Show-StoryPlot (Get-SelectedStory) } })
    $ui.BtnRemove.Add_Click({ Invoke-Safely { Remove-MyStory } })
    $ui.DtOwnIt.Add_Click({ $s = Get-SelectedStory; if ($s -and -not $script:DetailLoading) { Invoke-Safely { Set-Own $s ([bool]$ui.DtOwnIt.IsChecked) } } })
    $script:NotesTimer = New-Object Windows.Threading.DispatcherTimer
    $script:NotesTimer.Interval = [TimeSpan]::FromMilliseconds(800)
    $script:NotesTimer.Add_Tick({ Invoke-Safely { Save-Notes } })
    $ui.DtNotes.Add_TextChanged({ if (-not $script:DetailLoading) { $script:NotesTimer.Stop(); $script:NotesTimer.Start() } })
    $ui.DtNotes.Add_LostKeyboardFocus({ Invoke-Safely { Save-Notes } })
    $window.Add_PreviewKeyDown({
            param($s, $e)
            $ctrl = [Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control
            if ($ctrl -and $e.Key -eq 'N') { $e.Handled = $true; Invoke-Safely { Add-MyStory } }
            elseif ($ctrl -and $e.Key -eq 'F') { $e.Handled = $true; $ui.TxtFind.Focus() | Out-Null; $ui.TxtFind.SelectAll() }
            elseif ($e.Key -eq 'F1') { $e.Handled = $true; Show-Help }
        })

    $window.Add_ContentRendered({
            Invoke-Safely {
                Show-Stories
                if ($env:DWSC_TEST_HOOK) { . $env:DWSC_TEST_HOOK }
            }
        })
    $window.Add_Closing({
            Invoke-Safely { Save-Notes }
            $b = $window.RestoreBounds
            if ($b.Width -gt 0 -and $b.Height -gt 0) {
                $script:Settings.Window = '{0},{1},{2},{3},{4}' -f [int]$b.Left, [int]$b.Top, [int]$b.Width, [int]$b.Height, $(if ($window.WindowState -eq 'Maximized') { 1 } else { 0 })
            }
            Save-AppSetting
        })
    Write-AppLog "Started v$script:AppVersion from $script:ProgramDir"
    [void]$window.ShowDialog()
} catch {
    $inner = $_.Exception.InnerException
    $where = if ($inner -and $inner.ErrorRecord) { $inner.ErrorRecord.InvocationInfo.PositionMessage + ' ' + $inner.ErrorRecord.ScriptStackTrace } else { $_.InvocationInfo.PositionMessage }
    Write-AppLog "Error: $($_.Exception.Message) $where"
    [void][Windows.MessageBox]::Show("$script:AppName couldn't start:`n`n$($_.Exception.Message)`n`nDetails are in $script:LogPath", $script:AppName, 'OK', 'Error')
    exit 1
}
