# Installs the Genyard CLI (geny) for the user who runs it:
#   irm https://genyard.ai/install.ps1 | iex
#
# The options are environment variables, because a script that comes through a pipe gets no arguments:
#   $env:GENYARD_INSTALL_VERSION = '0.1.0'       install this CLI version, not the newest one
#   $env:GENYARD_INSTALL_DIR = 'D:\tools\geny'   install geny in this directory, not in %USERPROFILE%\.local\bin
#   $env:GENYARD_INSTALL_NO_MODIFY_PATH = '1'    do not change the user PATH
#
# All the code is in one function, so no variable and no preference stays in the session. The last line calls it, so a
# download that stops before the end runs no step. A failure is an error that stops the script: exit would close the window.

function Install-Geny {
    [CmdletBinding()]
    param()

    $ErrorActionPreference = 'Stop'
    # The progress bar of Invoke-WebRequest makes a download many times slower in Windows PowerShell 5.1.
    $ProgressPreference = 'SilentlyContinue'
    # The cleanup must remove the files that the .NET calls moved, also when the session of the user sets WhatIf.
    $WhatIfPreference = $false
    $help = 'Help: https://github.com/genyard/cli'

    # These two checks come before each other line, because an older PowerShell or a constrained language cannot run the rest.
    if ($PSVersionTable.PSVersion -lt [version]'5.1') {
        throw "The install needs Windows PowerShell 5.1 or PowerShell 7. This PowerShell is $($PSVersionTable.PSVersion).`ngeny was not installed.`n$help"
    }
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        throw "The install needs the language mode FullLanguage. This PowerShell has $($ExecutionContext.SessionState.LanguageMode).`ngeny was not installed.`n$help"
    }

    $target = $null

    function Exit-Install {
        param([string[]] $Lines = @())
        foreach ($line in $Lines) {
            [Console]::Error.WriteLine($line)
        }
        $text = "geny was not installed.`n$help"
        if ($target -and (Test-Path -LiteralPath $target)) {
            $text = "The installed geny did not change.`n$help"
        }
        # The mark tells the outer catch that this error has its text already, so the catch does not add a second text.
        $exception = [System.Exception]::new($text)
        $exception.Data['GenyardInstall'] = $true
        throw $exception
    }

    function Get-ErrorText {
        param([System.Management.Automation.ErrorRecord] $Record)
        $exception = $Record.Exception
        while ($exception.InnerException) {
            $exception = $exception.InnerException
        }
        $exception.Message
    }

    # A link to the installed geny gets no warning, also through more than one link. A link can hold a relative target,
    # which starts from the directory of the link. Windows PowerShell 5.1 has no method that gives the last target.
    function Test-LinkToFile {
        param([string] $Path, [string] $File)
        for ($hop = 0; $hop -lt 40; $hop++) {
            if ($Path -eq $File) {
                return $true
            }
            $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
            if (-not ($item -and $item.LinkType)) {
                return $false
            }
            $linkTargets = @($item.Target | Where-Object { $_ } | ForEach-Object { [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($item.DirectoryName, $_)) })
            if ($linkTargets -contains $File) {
                return $true
            }
            if ($item.LinkType -eq 'HardLink' -or $linkTargets.Count -eq 0) {
                return $false
            }
            $Path = $linkTargets[0]
        }
        $false
    }

    # The argument is the CPU of the machine from the registry, so that a test can give other values.
    function Get-GenyFileName {
        param([string] $Architecture)
        switch ($Architecture) {
            'AMD64' { 'geny-windows-x64.exe.gz' }
            'ARM64' { 'geny-windows-arm64.exe.gz' }
        }
    }

    # The redirect of latest names the tag. The two downloads then use that tag, so SHA256SUMS and the binary come from the
    # same CLI version. HttpWebRequest can stop at the redirect in Windows PowerShell 5.1 and in PowerShell 7.
    # HttpWebRequest sends no User-Agent, and a server can refuse a request without one. The downloads send the same value.
    $userAgent = 'geny-install'

    function Get-RedirectTarget {
        param([string] $Url)
        $request = [System.Net.WebRequest]::Create($Url)
        $request.AllowAutoRedirect = $false
        $request.UserAgent = $userAgent
        $response = $request.GetResponse()
        try {
            $response.Headers['Location']
        }
        finally {
            $response.Close()
        }
    }

    # An antivirus can keep a new file open for a short time after a write or a start, and a move of that file then fails with
    # a sharing violation (0x80070020). The argument Move lets a test give the failures.
    function Move-FileWithRetry {
        param(
            [string] $Source,
            [string] $Destination,
            [scriptblock] $Move = { param($From, $To) [System.IO.File]::Move($From, $To) }
        )
        for ($try = 1; ; $try++) {
            try {
                & $Move $Source $Destination
                return
            }
            catch {
                $exception = $_.Exception
                $shared = $false
                while ($exception) {
                    if ($exception -is [System.IO.IOException] -and $exception.HResult -eq -2147024864) {
                        $shared = $true
                    }
                    $exception = $exception.InnerException
                }
                if (-not $shared -or $try -eq 10) {
                    throw
                }
                Start-Sleep -Milliseconds (100 * $try)
            }
        }
    }

    if ($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) {
        Exit-Install 'This script installs only on Windows. Run this command:', '  curl -fsSL https://genyard.ai/install.sh | sh'
    }

    $dir = $env:GENYARD_INSTALL_DIR
    if ($dir) {
        if ($dir -notmatch '^([A-Za-z]:[\\/]|\\\\)') {
            Exit-Install "GENYARD_INSTALL_DIR must be an absolute path. Its value is `"$dir`"."
        }
        try {
            $dir = [System.IO.Path]::GetFullPath($dir).TrimEnd('\')
        }
        catch {
            Exit-Install (Get-ErrorText $_), "GENYARD_INSTALL_DIR must be an absolute path. Its value is `"$dir`"."
        }
        if ($dir.EndsWith(':')) {
            $dir += '\'
        }
    }
    else {
        if (-not $env:USERPROFILE) {
            Exit-Install 'USERPROFILE has no value. Set GENYARD_INSTALL_DIR to an absolute path.'
        }
        $dir = Join-Path $env:USERPROFILE '.local\bin'
    }
    if ($dir.Contains(';')) {
        Exit-Install "The install directory must not hold a semicolon, because the PATH separates its directories with semicolons. The directory is `"$dir`". Set GENYARD_INSTALL_DIR to a different directory."
    }

    # Join-Path stops on a drive that is not connected now. The failure must come in the install, with its text.
    # The target comes before the other checks, so that their failure text tells a user with an installed geny that it did not change.
    $target = [System.IO.Path]::Combine($dir, 'geny.exe')

    $version = $env:GENYARD_INSTALL_VERSION
    if ($version) {
        if ($version -notmatch '^v?([0-9]+\.[0-9]+\.[0-9]+)$') {
            Exit-Install "GENYARD_INSTALL_VERSION must be a CLI version with three numbers, for example 0.1.0. Its value is `"$version`"."
        }
        $version = $Matches[1]
    }

    $noModifyPath = $env:GENYARD_INSTALL_NO_MODIFY_PATH
    if ($noModifyPath -and $noModifyPath -ne '1') {
        Exit-Install "GENYARD_INSTALL_NO_MODIFY_PATH must be 1 or empty. Its value is `"$noModifyPath`"."
    }

    # Only the tests set this variable. They serve the files of a CLI version from a server on the local machine.
    $base = $env:GENYARD_INSTALL_BASE_URL
    if (-not $base) {
        $base = 'https://github.com/genyard/cli/releases'
    }
    $base = $base.TrimEnd('/')

    $work = Join-Path ([System.IO.Path]::GetTempPath()) ('geny-' + [guid]::NewGuid().ToString('N'))
    $staged = $null
    $madeDir = $null
    $installed = $false
    try {
        # A geny that runs keeps its file open, so an earlier install could not delete its old file. Each old file that no
        # geny runs now goes, and the next old file gets the first free name.
        Get-ChildItem -LiteralPath $dir -Filter 'geny.exe*.old' -File -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^geny\.exe(\.\d+)?\.old$' } |
            Remove-Item -Force -Confirm:$false -ErrorAction SilentlyContinue
        $old = "$target.old"
        $number = 0
        while (Test-Path -LiteralPath $old) {
            $number++
            $old = "$target.$number.old"
        }

        # The CPU of the machine decides, not the CPU of this PowerShell: an x86 or x64 PowerShell also runs on an arm64 machine.
        $architecture = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -Name PROCESSOR_ARCHITECTURE).PROCESSOR_ARCHITECTURE
        $file = Get-GenyFileName $architecture
        if (-not $file) {
            Exit-Install "geny has no binary for this system (Windows $architecture). It runs on Linux, macOS, and Windows, with an x64 or an arm64 CPU."
        }

        if (-not $version) {
            $url = "$base/latest"
            try {
                $location = Get-RedirectTarget $url
            }
            catch {
                Exit-Install (Get-ErrorText $_), "The download of $url failed."
            }
            $tag = ("$location" -split '/')[-1]
            if ($tag -notmatch '^v([0-9]+\.[0-9]+\.[0-9]+)$') {
                Exit-Install "The redirect goes to `"$location`", which names no CLI version.", "The download of $url failed."
            }
            $version = $Matches[1]
        }

        $null = [System.IO.Directory]::CreateDirectory($work)

        $url = "$base/download/v$version/SHA256SUMS"
        $sums = Join-Path $work 'SHA256SUMS'
        try {
            Invoke-WebRequest -UseBasicParsing -UserAgent $userAgent -Uri $url -OutFile $sums
        }
        catch {
            $response = $_.Exception.Response
            if ($null -ne $response -and [int]$response.StatusCode -eq 404) {
                Exit-Install "geny $version does not exist. The list is at https://github.com/genyard/cli/releases"
            }
            Exit-Install (Get-ErrorText $_), "The download of $url failed."
        }

        $url = "$base/download/v$version/$file"
        $gz = Join-Path $work $file
        try {
            Invoke-WebRequest -UseBasicParsing -UserAgent $userAgent -Uri $url -OutFile $gz
        }
        catch {
            Exit-Install (Get-ErrorText $_), "The download of $url failed."
        }

        $expected = $null
        foreach ($line in [System.IO.File]::ReadAllLines($sums)) {
            $parts = $line.Trim() -split '\s+', 2
            if ($parts.Count -eq 2 -and $parts[1].TrimStart('*') -ceq $file) {
                $expected = $parts[0].ToLowerInvariant()
            }
        }
        $got = (Get-FileHash -Algorithm SHA256 -LiteralPath $gz).Hash.ToLowerInvariant()
        if ($expected -ne $got) {
            Remove-Item -LiteralPath $gz -Force -Confirm:$false
            if (-not $expected) {
                $expected = "no line for $file in SHA256SUMS"
            }
            Exit-Install "The sha256 of $file is wrong.", "  expected: $expected", "  got:      $got"
        }

        if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
            $parent = $dir
            while ($parent -and -not (Test-Path -LiteralPath $parent)) {
                $madeDir = $parent
                $parent = Split-Path -Parent $parent
            }
            $null = [System.IO.Directory]::CreateDirectory($dir)
        }

        # Windows starts only a file whose name ends in .exe.
        $staged = Join-Path $dir ('.geny-' + [guid]::NewGuid().ToString('N') + '.exe')
        $source = [System.IO.File]::OpenRead($gz)
        try {
            $gzip = New-Object System.IO.Compression.GZipStream($source, [System.IO.Compression.CompressionMode]::Decompress)
            $destination = [System.IO.File]::Create($staged)
            try {
                $gzip.CopyTo($destination)
            }
            finally {
                $destination.Close()
            }
        }
        finally {
            $source.Close()
        }

        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $staged
        $startInfo.Arguments = '--version'
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        try {
            $process = [System.Diagnostics.Process]::Start($startInfo)
            $errorOutput = $process.StandardError.ReadToEndAsync()
            $output = ($process.StandardOutput.ReadToEnd() + $errorOutput.Result).Trim()
            $process.WaitForExit()
        }
        catch {
            Exit-Install "geny $version does not start on this machine.", (Get-ErrorText $_)
        }
        if ($process.ExitCode -ne 0) {
            $lines = @("geny $version does not start on this machine.")
            if ($output) {
                $lines += $output
            }
            Exit-Install ($lines + "Exit status: $($process.ExitCode)")
        }

        # Windows can rename a file that runs, but it cannot replace or delete it. The rename lets the install complete while geny runs.
        if (Test-Path -LiteralPath $target) {
            Move-FileWithRetry $target $old
            try {
                Move-FileWithRetry $staged $target
            }
            catch {
                Move-FileWithRetry $old $target
                throw
            }
            Remove-Item -LiteralPath $old -Force -Confirm:$false -ErrorAction SilentlyContinue
        }
        else {
            Move-FileWithRetry $staged $target
        }
        $staged = $null
        $installed = $true
    }
    catch {
        if ($_.Exception.Data['GenyardInstall']) {
            throw
        }
        Exit-Install (Get-ErrorText $_)
    }
    finally {
        if ($staged) {
            Remove-Item -LiteralPath $staged -Force -Confirm:$false -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $work -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
        if (-not $installed -and $madeDir) {
            Remove-Item -LiteralPath $madeDir -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
        }
    }

    [Console]::Out.WriteLine("geny $version is installed: $target")

    # A PATH that cannot be changed is not a failure: geny is installed, and the text tells the user what to do.
    $sameDir = { param($entry) [Environment]::ExpandEnvironmentVariables($entry).TrimEnd('\') -eq $dir.TrimEnd('\') }
    $inSession = @($env:Path -split ';') | Where-Object { & $sameDir $_ }
    if ($noModifyPath -eq '1') {
        # The window of the user and the next steps use the PATH of this session, which has the machine PATH also.
        if (-not $inSession) {
            [Console]::Out.WriteLine("$dir is not in the PATH. Add it to your user PATH.")
        }
    }
    else {
        try {
            $environment = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
            try {
                $userPath = [string]$environment.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                $entries = @($userPath -split ';' | Where-Object { $_ })
                if (-not ($entries | Where-Object { & $sameDir $_ })) {
                    $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
                    if ($environment.GetValueNames() -contains 'Path') {
                        $kind = $environment.GetValueKind('Path')
                    }
                    $environment.SetValue('Path', (@($dir) + $entries) -join ';', $kind)

                    # Explorer reads the user PATH again only after this message. Terminals that it starts then get the new PATH.
                    if (-not ('Genyard.Install.NativeMethods' -as [type])) {
                        Add-Type -Namespace Genyard.Install -Name NativeMethods -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
                    }
                    $result = [UIntPtr]::Zero
                    $null = [Genyard.Install.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)

                    [Console]::Out.WriteLine("Added $dir to your user PATH. This window has it now. Open each other terminal again.")
                }
            }
            finally {
                $environment.Close()
            }
        }
        catch {
            [Console]::Out.WriteLine("$dir is not in the PATH. Add it to your user PATH.")
        }
        if (-not $inSession) {
            $env:Path = "$dir;$env:Path"
        }
    }

    $found = Get-Command geny -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found -and -not (Test-LinkToFile $found.Path $target)) {
        [Console]::Error.WriteLine("Warning: a different geny comes first in the PATH: $($found.Path). Your shell runs that file. Remove it, or put $dir before it in the PATH.")
    }

    [Console]::Out.WriteLine('')
    [Console]::Out.WriteLine('Next steps:')
    [Console]::Out.WriteLine('  geny login           Sign in to Genyard.')
    [Console]::Out.WriteLine('  geny skill install   Give the Genyard skill to your agent.')
}

Install-Geny
