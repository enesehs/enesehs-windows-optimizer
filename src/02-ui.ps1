# ==============================================================================
# 02-ui.ps1 - Adaptive Console, Retro ASCII Banner, Box Menus & Selection Input
# ==============================================================================

$Script:GlyphCheck  = [string][char]0x2713
$Script:GlyphCross  = [string][char]0x2717
$Script:GlyphWarn   = [string][char]0x26A0
$Script:GlyphBullet = [string][char]0x2022
$Script:GlyphDeg    = [string][char]0x00B0

$Script:BoxTL = [string][char]0x2554
$Script:BoxTR = [string][char]0x2557
$Script:BoxBL = [string][char]0x255A
$Script:BoxBR = [string][char]0x255D
$Script:BoxH  = [string][char]0x2550
$Script:BoxV  = [string][char]0x2551
$Script:BoxML = [string][char]0x2560
$Script:BoxMR = [string][char]0x2563

function Expand-RetroArt {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Template
    )

    $s = $Template
    $s = $s.Replace("1", ([string][char]0x2591))
    $s = $s.Replace("2", ([string][char]0x2592))
    $s = $s.Replace("3", ([string][char]0x2593))
    $s = $s.Replace("4", ([string][char]0x2588))
    $s = $s.Replace("^", ([string][char]0x2580))
    $s = $s.Replace("_", ([string][char]0x2584))
    return $s
}

function Initialize-ConsoleWindow {
    # Skip Win32 resizing inside Windows Terminal (ConPTY) or non-interactive hosts
    if (-not [string]::IsNullOrEmpty($env:WT_SESSION)) {
        return
    }
    if ($Host.Name -ne "ConsoleHost") {
        return
    }

    try {
        if (-not ("EnesehsWin32.ConsoleNative" -as [type])) {
            $signature = @"
[DllImport("user32.dll")]
public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
[DllImport("user32.dll")]
public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")]
public static extern int GetSystemMetrics(int nIndex);
"@
            Add-Type -MemberDefinition $signature -Name "ConsoleNative" -Namespace "EnesehsWin32" -ErrorAction Stop | Out-Null
        }

        $hwnd = [EnesehsWin32.ConsoleNative]::GetConsoleWindow()
        if ($hwnd -ne [IntPtr]::Zero) {
            $screenW = [EnesehsWin32.ConsoleNative]::GetSystemMetrics(0)
            $screenH = [EnesehsWin32.ConsoleNative]::GetSystemMetrics(1)
            if ($screenW -gt 640 -and $screenH -gt 480) {
                $targetW = [math]::Min(1200, [math]::Floor($screenW * 0.85))
                $targetH = [math]::Min(820, [math]::Floor($screenH * 0.85))
                $posX    = [math]::Max(0, [math]::Floor(($screenW - $targetW) / 2))
                $posY    = [math]::Max(0, [math]::Floor(($screenH - $targetH) / 2))

                # HWND_TOP (0) instead of HWND_TOPMOST (-1) so window never pins above UAC/other apps
                [void][EnesehsWin32.ConsoleNative]::SetWindowPos($hwnd, [IntPtr]::Zero, $posX, $posY, $targetW, $targetH, 0x0040)
            }
        }

        $maxW   = $Host.UI.RawUI.MaxWindowSize.Width
        $maxH   = $Host.UI.RawUI.MaxWindowSize.Height
        $wantW  = [math]::Min(120, $maxW)
        $wantH  = [math]::Min(40, $maxH)

        if ($wantW -ge 80 -and $wantH -ge 24) {
            $buf        = $Host.UI.RawUI.BufferSize
            $buf.Width  = [math]::Max($buf.Width, $wantW)
            $buf.Height = [math]::Max($buf.Height, 3000)
            $Host.UI.RawUI.BufferSize = $buf

            $win        = $Host.UI.RawUI.WindowSize
            $win.Width  = $wantW
            $win.Height = $wantH
            $Host.UI.RawUI.WindowSize = $win

            $buf.Width = $wantW
            $Host.UI.RawUI.BufferSize = $buf
        }

        $Host.UI.RawUI.BackgroundColor = "Black"
        $Host.UI.RawUI.ForegroundColor = "White"
        Clear-Host
    }
    catch {
        Write-Log -Level Warning -Message ("Adaptive console resize skipped: {0}" -f $_.Exception.Message)
    }
}

function Get-ConsoleWidth {
    try {
        $w = $Host.UI.RawUI.WindowSize.Width
        if ($w -ge 60) { return $w }
    }
    catch {
        $null = $_
    }
    return 100
}

function Get-MenuInnerWidth {
    $cw = Get-ConsoleWidth
    $target = [math]::Min(94, [math]::Max(68, $cw - 6))
    return $target
}

function Write-Centered {
    param(
        [string]$Text = "",
        [ConsoleColor]$ForegroundColor = "White"
    )

    $width = Get-ConsoleWidth
    $pad   = [math]::Max(0, [math]::Floor(($width - $Text.Length) / 2))
    Write-Host ((" " * $pad) + $Text) -ForegroundColor $ForegroundColor
}

function Write-BoxTop {
    param([int]$InnerWidth = (Get-MenuInnerWidth), [ConsoleColor]$Color = "White")
    Write-Centered ($Script:BoxTL + ($Script:BoxH * $InnerWidth) + $Script:BoxTR) -ForegroundColor $Color
}

function Write-BoxDivider {
    param([int]$InnerWidth = (Get-MenuInnerWidth), [ConsoleColor]$Color = "White")
    Write-Centered ($Script:BoxML + ($Script:BoxH * $InnerWidth) + $Script:BoxMR) -ForegroundColor $Color
}

function Write-BoxBottom {
    param([int]$InnerWidth = (Get-MenuInnerWidth), [ConsoleColor]$Color = "White")
    Write-Centered ($Script:BoxBL + ($Script:BoxH * $InnerWidth) + $Script:BoxBR) -ForegroundColor $Color
}

function Write-BoxTitle {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [int]$InnerWidth = (Get-MenuInnerWidth),
        [ConsoleColor]$BorderColor = "White",
        [ConsoleColor]$TitleColor = "Cyan"
    )

    $trimmed  = if ($Title.Length -gt ($InnerWidth - 2)) { $Title.Substring(0, $InnerWidth - 2) } else { $Title }
    $leftPad  = [math]::Floor(($InnerWidth - $trimmed.Length) / 2)
    $rightPad = $InnerWidth - $trimmed.Length - $leftPad
    $outerPad = [math]::Max(0, [math]::Floor(((Get-ConsoleWidth) - ($InnerWidth + 2)) / 2))

    Write-Host (" " * $outerPad) -NoNewline
    Write-Host $Script:BoxV -NoNewline -ForegroundColor $BorderColor
    Write-Host ((" " * $leftPad) + $trimmed + (" " * $rightPad)) -NoNewline -ForegroundColor $TitleColor
    Write-Host $Script:BoxV -ForegroundColor $BorderColor
}

function Write-BoxRow {
    param(
        [string]$Text = "",
        [string]$Badge = "",
        [ConsoleColor]$BadgeColor = "DarkGray",
        [ConsoleColor]$TextColor = "White",
        [ConsoleColor]$BorderColor = "White",
        [int]$InnerWidth = (Get-MenuInnerWidth)
    )

    $outerPad = [math]::Max(0, [math]::Floor(((Get-ConsoleWidth) - ($InnerWidth + 2)) / 2))
    $prefix   = "  "
    $suffix   = if ($Badge) { " " + $Badge + "  " } else { "  " }
    $avail    = [math]::Max(1, $InnerWidth - $prefix.Length - $suffix.Length)
    $shown    = if ($Text.Length -gt $avail) { $Text.Substring(0, [math]::Max(1, $avail - 3)) + "..." } else { $Text }
    $gap      = [math]::Max(0, $avail - $shown.Length)

    Write-Host (" " * $outerPad) -NoNewline
    Write-Host $Script:BoxV -NoNewline -ForegroundColor $BorderColor
    Write-Host ($prefix + $shown + (" " * $gap)) -NoNewline -ForegroundColor $TextColor
    if ($Badge) {
        Write-Host (" " + $Badge) -NoNewline -ForegroundColor $BadgeColor
        Write-Host "  " -NoNewline
    }
    else {
        Write-Host "  " -NoNewline
    }
    Write-Host $Script:BoxV -ForegroundColor $BorderColor
}

function Format-StateBadge {
    param([string]$State)

    switch ($State) {
        "Applied"     { return @{ Text = "[ON]";      Color = "Green" } }
        "NotApplied"  { return @{ Text = "[OFF]";     Color = "DarkGray" } }
        "Partial"     { return @{ Text = "[PARTIAL]"; Color = "Yellow" } }
        "Unsupported" { return @{ Text = "[N/A]";     Color = "DarkYellow" } }
        default       { return @{ Text = "[?]";       Color = "DarkGray" } }
    }
}

function Get-SkullFrames {
    return @(
        @'
                                              
                =+++*++++++==-                
             ++***######***+++=-:             
           +**######%#%####***++=-:           
          +*###%%%%%%%%%%%###**+==-:          
         +**##%%%%@@@@@@@%%###*++==-:         
        =+**##%%%@@@@@@@@@%%##*++=--:.        
        =+**##%%%@@@@@@@@@%%##*++=--:.        
        -=+*##%%%@@@@@@@@@%%##**+=-:..        
         -=#%%@+.  %@@@@@@*  .*#*+=..         
         :=+*+       -==.       =-:..         
         =*#%%       +--:       %#+=.         
         *#%@@@*    %    #    %@@%*=-         
         :==++=+*@%%%    #*#@#++==:..         
            ...=*#%%@@=+@%#*+=:...            
                ++**+-%%.=*=-:                
                -==*+***+==:..                
                 =++++++==-:.                 
                   ........                   
                                              
'@,
        @'
                                              
                =++++++++++==-                
             =+***######****++==-             
           =+*#############***++=-:           
          +**###%%%%%%%%%%###**++=-:.         
         +**##%%%%@@@@@@@%%%##**+==-:.        
        -+**##%%%@@@@@@@@@%%##**+==-:.        
        -+**##%%%@@@@@@@@@%%##*++==-:.        
        -+*##%%%%@@@@@@@@%%%##*+==-:..        
        -*#%*  .*@@@@@%.  :@%#*+-..:..        
         ==       ==-        ==-:....         
        *#%       =--        %#*+=..          
       +#%@@%    %    %   +%@@@#*=:           
        -====#@%#%   %%#@@++++==:..           
           .:+*#%%#+#@@%#**-...               
              +++*+.-:-#*+-.                  
               -=*+***+==-:.                  
               -=++++++==-..                  
                  .......                     
                                              
'@,
        @'
                                              
                 =+++*+++++==-                
             =+***######****++==-:            
           =+*######%%#####***++==-:          
          +**###%%%%%%%%%%###**++==-:         
         =**##%%%%@@@@@@@%%%##**++=-:.        
         +**##%%%@@@@@@@@@%%##**++=--:.       
        -+**##%%%@@@@@@@@@%%##*++==-::.       
        =**##%%%%@@@@@@@@%%##**+==--:..       
       +*#. *%%%%@+.  :@@%%#+=--=--:..        
        =     :=+:       +**==---::..         
       *%       --       %%#**=:....          
      +#%@#   ##   %   #%@@@#*=-..            
       -=++##*#   #%%@*==+++=-:.              
          .=+#%%#@@@@%%#=...                  
            ==+#*:**##*=-.                    
             -==%%+**+==-.                    
              -=++++++==:.                    
                ........                      
                                              
'@,
        @'
                                              
                 =++***+++++==-               
              +***######*****++==-            
            +*#####%%%######***++=-:          
          +**##%%%%%%%%%%%####**++=--.        
         =**##%%%%@@@@@@@%%%##**++==-:.       
         +**##%%%@@@@@@@@@%%%##*++==-:.       
        -+**##%%%@@@@@@@@@%%##**++=--:.       
        +**##%%%%@@@@@@@@%%##**++==-::.       
       +. ####%.. *@@@%%#*+=+++==--::..       
       =   .-=-=    .**##*+====--::...        
       #     ::+     %%%##*+-::::...          
      +#@    #  ## *%@@@@%*+-......           
      :-=+#+   %%%#-==+++--:...               
          =*#*%@@@@@*-...                     
          :=+=*#%%%#*+-..                     
            -++=**++++=:.                     
             -=++++++=-:.                     
               .......                        
                                              
'@,
        @'
                                              
                 =+++**+++++==-               
              +***######*****++==-            
            +*####%%%%%#####***++==-.         
          +**###%%%%%%%%%%%###**++==-:        
         =**##%%%%@@@@@@@@%%%##**++=-:.       
         +**##%%%@@@@@@@@@@%%##**++=--:       
        -+**##%%%@@@@@@@@@@%%##**+==-:..      
        +**###%%%@@@@@@@@%%%##**+==--:..      
       -+**#..:#%@@@%%######**++==--:..       
       : .-++    =#%%##****++===--::..        
       *    :    #%%%##*+===----:....         
      =#%     #-#%@@@@%*+-...:.....           
       -=+*  #%+-==+===-......                
         =*##%@@%#-.....                      
         :=#**#%%#*+=-.                       
           =++++****+=:                       
            -=++***+=-.                       
              .......                         
                                              
'@,
        @'
                                              
                 =+++***++++==-               
              +***#######****+++=-:           
            +**####%%%%%#####**+++=-:         
          +**###%%%%%%%%%%%###***++=-:        
         =**##%%%%@@@@@@@@%%%##**++==-:       
         +**##%%%@@@@@@@@@@%%%##*++==-:.      
        -+**##%%%@@@@@@@@@@%%##**++==-:.      
        =+*##%%%@@@@@@@@@%%%##**++==-:..      
       =++.-#%%@@@@%%%%%####**++==--:..       
        :=*  =**#@@%%%%****+++==--::..        
        =  - *#%%%###***++===---::...         
        #   =*%@@@@%#*-..:-::::....           
        -= #*-=++++=:........                 
         +##%#*-.......                       
         =+*##%##*+=-.                        
          -==+*##%#*=-                        
           :-=+****+-:                        
              ......                          
                                              
'@,
        @'
                                              
                 =++****++++==-               
              +***########***+++=-:           
            +**####%%%%%#####***++=-:         
          +**###%%%%%%%%%%%%###**++=-:        
         =**##%%%%@@@@@@@@@%%%##**+==-:       
         +**##%%%@@@@@@@@@@@%%##**+==-:.      
        -+**##%%%%@@@@@@@@@@%%##*++==-:.      
        =**##%%%@%%%@@@@@%%%%##*++==-:..      
       -.*##%@@@%%##%%%%%####**++==-:..       
        -*-+*%@@@@%%#******+++===-::...       
          :*#%%%%##%%*+++====---::...         
          *#%@@@@%*=::------:::....           
          :==+++-..::.......                  
         *##+.....--:..                       
         =**####**+=:.                        
          -=+*#%@%#*=.                        
           :=++***+=:.                        
              ......                          
                                              
'@,
        @'
                                              
                 =++***++++++=-               
              +***########***+++=-:           
            +*#####%%%%%%####***++=-:         
          +**###%%%%%%%%%%%%###**++=-:        
         =**##%%%%@@@@@@@@@%%%##**+==-:       
         +**##%%%@@@@@@@@@@@%%##**+==-:.      
        -+**###%%%@@@@@@@@@@%%##*++=--:.      
        +*#######%%%@@@@@@%%%##*++==-:..      
       -*#%%@%#*####%%%%%####**++==-:..       
        .+*#@@@%***********+++===-::..        
        =*#%%%%@@@#+++++++====--::...         
        *#%@@@@*+=----------::.....           
        :==++-..--:::.:......                 
         +=....-+++=-..                       
         =+*#####*+=-.                        
          :=+#%@@%#*=:                        
           :=+****+=:.                        
              ......                          
                                              
'@,
        @'
                                              
                 =++***+*+++==-               
              +***#######*****++=-            
            +**#####%%%%%####***++=-.         
          +**###%%%%%%%%%%%%###**++=-:        
         =**###%%%%@@@@@@@@%%%##**+==-.       
         +**###%%%@@@@@@@@@@%%##**+==-:       
        -+***##%%%@@@@@@@@@@%%##*++=--:.      
        +*****###%%%%@@@@@%%%##*++=--:..      
       +#%#*****#####%%%%####**++=--:..       
       -+#%%#*++***********+++===-::..        
       +##%%@@@#+=+++++++=====--::...         
      =*#%@@@%===---------::.......           
       -=+=:.:---::..:........                
         =...:=****+=:..                      
         :=**#%%%#*+=:.                       
           =+#%@@@%#+-:                       
            -+****++=:.                       
              .......                         
                                              
'@,
        @'
                                              
                 =++++**++++==-               
              +****######****++==-            
            +**####%%%%%#####**++==:          
          +**###%%%%%%%%%%%%##***+=--.        
         =+*###%%%%@@@@@@@@%%##**++=-:.       
         +**###%%%@@@@@@@@@@%%##*++=-:.       
        -++**##%%%@@@@@@@@@@%%##*+==-:.       
        +++***###%%%%@@@@@%%%##*++=-::.       
       *#+=++****####%%%%###**++==-:...       
       =*#*+=++++**********+++==--:...        
       *##%%%+====+++++++====--::...          
      +#%@@#*+=---------::.........           
      :==-:-==--:..............               
          ..-=*##%#*=:...                     
          :=+*#%%%%#+=-:.                     
            =*#@@@@%*+=-.                     
             =+**##++=-:.                     
               .......                        
                                              
'@,
        @'
                                              
                 +++++**++++=-                
             =+***#######****++=-:            
           =+**####%%%%#####***++=-:          
          +**###%%%%%%%%%%%###**++=-:         
         =+*###%%%%@@@@@@@%%%##**+==-.        
         +**###%%%@@@@@@@@@%%##**+==-:.       
        -++**##%%%@@@@@@@@@%%##*++=--:.       
        -=+***###%%%%@@@@%%%##*++==-:..       
       +=-=++****####%%%####**++=--:..        
        ++--=++++*********+++===-::..         
       *###+--====++++++=====--::...          
      +*#%#+=-::------::..........            
       ----===-:................              
          ..-=*#%%%#=-:.....                  
            =+*#%@@@#**+-.                    
             =*#@@@@%#**=:                    
              =+**##**+=:.                    
                ........                      
                                              
'@,
        @'
                                              
                -+++++*++++==-                
             =+***######****++==-             
           =***####%%%%#####**++==:           
          +**###%%%%%%%%%%###**++=--.         
         +**###%%%@@@@@@@@%%##**+==-:.        
        -+**##%%%@@@@@@@@@@%%#**++=-:.        
        =++**##%%%@@@@@@@@@%%#**+==-:.        
        -=+***###%%%@@@@@%%##**+==-::.        
        --=++***#####%%####**++==-::..        
         --==++++*********+++==--:...         
        +*+:--====+++++=====--::....          
       +*#*=-.:-----::.............           
        ---=--:.................::.           
           .:-+*#%##===-::-:...               
              =*#%%@@%%#*+-.                  
               +#%@@@@%%#+=.                  
               -+**####*+-:.                  
                  .......                     
                                              
'@,
        @'
                                              
                =+++++*++++==-                
             +****#####*****++==-             
           +**#####%%%#####***++=-:           
          +*###%%%%%%%%%%%###**++=-:          
         +**##%%%%@@@@@@@%%%#**++==-.         
        =+**##%%%@@@@@@@@@%%##*++==-:.        
        =+**###%%@@@@@@@@@%%##*++=--:.        
        -=+**###%%%%@@@@%%%##*++=--:..        
         ==++***####%%%####*++==--:..         
         :-==+++*********+++==--::...         
         ==:--===++++++====---::.....         
         **=.::-::::...............-:         
         :-=--:..................:-:.         
             .-=+***=====-===-...             
                +*#%@@@@%#*+-.                
                -*#%@@@@@%*+-.                
                 =+*#%%%#*=-.                 
                   ........                   
                                              
'@,
        @'
                                              
                +++++*++++==-:                
             +***######****+++=-:             
           +**####%%%######**++==-:           
         =**###%%%%%%%%%%###**++==-:          
        =+*###%%%@@@@@@@%%%##**++=--.         
        =**##%%%@@@@@@@@@%%%#**++=-::.        
        =+**##%%%@@@@@@@@%%##**+==-:..        
        =++**###%%%@@@@%%%##**+==--:..        
        -=+++**#####%%####**++==-::...        
         :-=++++********++++==--:....         
          .---===+++++=====--:::...:--        
           +.:::.........::::.....-=+-.       
           .---..................:---:        
               .:=++======***+=-:..           
                  +*#%%@@@%#*+-.              
                  +#%@@@@@@#*+:               
                  :++##%%#*+=:.               
                     .......                  
                                              
'@,
        @'
                                              
                +++++*++++==-                 
            =+***#####*****++==-.             
          +**####%%%%#####***++==-.           
         +*###%%%%%%%%%%%###**++==-.          
        +**##%%%%@@@@@@@%%%##**+==-:.         
       =+**##%%@@@@@@@@@@%%##**++=-:.         
       =+**##%%%@@@@@@@@@%%##*++==-:..        
       -=+**###%%%@@@@@%%%##*++==--:..        
        -=++***####%%%####**++==-::....       
         -==+++*********+++===--:...::        
          :--===++++++=====--::...:++=-       
            ........::::::::....:-+*#+-.      
              .................:--==--.       
                  .==----=#%##*+-:..          
                    +*#%%%@@%#*=-.            
                    +#%%@@@@%#+-.             
                    -+######+=-.              
                      ........                
                                              
'@,
        @'
                                              
               =++++**++++==-                 
            +***######*****++==-              
          +**####%%%%#####***++=--            
        =+*###%%%%%%%%%%%###**++==-.          
       -+*##%%%%@@@@@@@@%%###**+==-:.         
       =**##%%%@@@@@@@@@@%%##**+==-:.         
       =+**##%%@@@@@@@@@%%%##*++==-:..        
       =++**##%%%%@@@@%%%###*++==--:..        
       :=++***####%%%%###**+++==-::.-=-       
        :-=++++*********+++===--:.:==-.       
          :-====++++++=====--:::-*##*+-       
           ......:::::---:::..:-=*#%#+=:      
               ..............:--===---..      
                     :---*#%@##+=-..          
                     -**##%@%%#*+-:.          
                     =*##%@@@@#+=.            
                     :+****##+=-.             
                        .......               
                                              
'@,
        @'
                                              
               ++++++*++++==-                 
            +***#######****++==-              
         =+*####%%%%%#####***++==-            
        +*###%%%%%%%%%%%%###**++==-:          
       +**##%%%%@@@@@@@@%%###**++=-:.         
       +**##%%%@@@@@@@@@@%%##**++=-:.         
      -+**##%%%@@@@@@@@@%%%##*++==-:..        
      :=+**###%%%@@@@@%%%%##*++==----:        
       -=++***####%%%%####**++==--=++=:       
        -==+++**********+++===--=+**+:.       
         :--===+++++++=====---+%@%##+=:       
           .....::-------:::-=+*@@@%*+-.      
                ...........::-==---=-:.       
                      .:-+#%##*+-:...         
                       +**#%%%%#*=-..         
                       +*#%@@@@#+-.           
                       =+*****+=:.            
                         .......              
                                              
'@,
        @'
                                              
               +++**++++++==-                 
           =+***#######****++==-              
         +**#####%%%%%####***++==-            
        +*###%%%%%%%%%%%%###**++==-.          
       +*###%%%@@@@@@@@@%%%##**++=-:.         
      =+*###%%%@@@@@@@@@@%%##**++=--.         
      =+**##%%%@@@@@@@@@@%%##**+==-::.        
      -++**###%%%@@@@@@%%%##**++++==-.        
       ==++***####%%%%####**++++*%#*=-.       
        -==+++**********++++=+#%%%*=:.        
         :--====+++++++====*%@@%%#*+=.        
           ...::-----------=+*%@@%#*=-        
                 ........::-==-:===::.        
                       .=+*##*=:....:         
                        =*##%%%#*+=-.         
                        +#%@@@@#+-:.          
                        =+*****+-..           
                          ......              
                                              
'@,
        @'
                                              
               +++***+++++==-                 
           =+**########****++==-              
         +**#####%%%%%#####**++==-            
        +*###%%%%%%%%%%%%###**++==-:          
       +**##%%%@@@@@@@@@%%%##**++=-:.         
      =+*###%%%@@@@@@@@@@%%%##*++=--:         
      =+**##%%%@@@@@@@@@@%%##**++=--:.        
      =++**###%%%@@@@@@%%%#####**+==-.        
       ==++**#####%%%%####**#%@@%#+=-..       
       .-==+++************#%@@@%#=-.*.        
         :--====++++++++#%@@%%%#**=.          
           ..:---------===#%@@@@%*=-          
                  ..:..::---.=++=::.          
                       .=+++-....-==:         
                        =**#####*+=-.         
                        +#%%@@%*+-:.          
                        =+*##*+=-..           
                          ......              
                                              
'@,
        @'
                                              
               +++****++++==-                 
           =+**########****+++=-              
         +**####%%%%%%#####**++==-            
        +*###%%%%%%%%%%%%%###**++=-.          
       +**##%%%%@@@@@@@@%%%###*++=-:.         
      =+**##%%%@@@@@@@@@@@%%##*++=--.         
      =+**###%%%@@@@@@@@@@%%##**+==-..        
      -=+**###%%%%@@@@@%@@@%%##*++=-:.        
       ==++***####%%%%%##%@@@%#*++..-..       
        -==+++*********%@@@@@*+=:  #-.        
         :--===++++++#%%%%%%##*+- .  .        
           .:----------*%@@@@%#*-.   =        
                 .::..:::=+++=-:.== ..        
                       -==:...:=+*+=:         
                        +***####*+=:.         
                        *#%%%#*+=-..          
                        ++****+-:..           
                          ......              
                                              
'@,
        @'
                                              
               ++++***++++==-                 
            +***#######****++==-              
         =+**####%%%%%#####**+++=-            
        +**###%%%%%%%%%%%%###**+==-:          
       =**###%%%@@@@@@@@@%%%##**+=--.         
       +**###%%%@@@@@@@@@@%%##**+==-.         
      =+**###%%%@@@@@@@@@@%%##*++=--:.        
      -=+***###%%%%@@@@@@@%%##**++=-:.        
       -=++***#####%#%%@@@@%##=...+--:.       
        -==++++****#%%%%%%#*:    #+.. .       
         :--===+++*###%%%%#*+    .    -       
           .::----:=*%%@@@@#+=.=     #=.      
                ....:.+++==-:.:+*  --:.       
                      ::...:*#%#*+==.         
                       =+*#####*==#..         
                       *####*++=-:.           
                       =+***++=-:.            
                         .......              
                                              
'@,
        @'
                                              
               =+++***++++==-                 
            +***#######****++==-              
          +**####%%%%%#####**++==-            
        =**###%%%%%%%%%%%%###**+==-:          
       =+**##%%%%@@@@@@@@%%%##*++=-:.         
       =+*###%%%@@@@@@@@@@%%##**+=-:.         
       =+**###%%%@@@@@@@@@%%##*++=-:..        
       =++**###%%%@@@@@@%%%%##**++=--:        
       :=++****#####%@@%%%#= .:#++== .:       
        :-=++++**####%#*+.    *+-..   .       
          :-===+**##%%%##     +..     =       
           .::-:=*#%@@@@#+- **  =    %+:      
               ...=++++=-:.+###   :==-..      
                     ...-*@@@%%*-+-.          
                     -=+*##%##*=.-..          
                     =**#**+++.--.            
                     .=+***+==-:.             
                        .......               
                                              
'@,
        @'
                                              
                +++***++++==-                 
            =+***#######***+++=-:             
          +**#####%%%%#####***+==-.           
         +**###%%%%%%%%%%%###**+==-:          
        +**###%%%%@@@@@@@%%%##*++=-:.         
       =+**###%%%@@@@@@@@@%%##*++=--.         
       =+***##%%%@@@@@@@@@%%##*++=-:..        
       -=+***##%%%@@@@@@@@%%##**++==-.        
        -=++**+*##%%@@%.  .+%#***= .=-:       
         -==++****#*+       =--.     .        
          :--=+##%%%#       ::       *-       
            .-*#%@@@%#+   #   ++   %@*=:      
              -==+++=-:=#%%+   *=+*==-.       
                  ..:=%@@@@@%+*+=:..          
                    =+*#%%=*=+%+..            
                    ++**+**+#*.:.             
                    -=+++++==-:.              
                      ........                
                                              
'@,
        @'
                                              
                =++**+++++==-:                
             +***#######***+++=-:             
           +**#####%%######***+==-:           
         =+*###%%%%%%%%%%%###**+==-:          
        =+*###%%%%@@@@@@@%%%##*++=-:.         
        ++*###%%%@@@@@@@@@%%##*++=--..        
        =+**##%%%@@@@@@@@@%%##*++=-:..        
        =++**#%%%%@@@@@@@@%%##**++=-:.        
        -=++=*#%%@@.  .%@@%%%=.  ++=-.        
         :-==+**+        ==-       :.         
          .:*#%%%        -:.       #+-        
           +#%@@@%*-   %    #    @@%*=.       
           :==+++===%@%%*   #+*%*+=-:.        
               ..:+#%@@@@+=##*=-:..           
                  =*##*+.=.-*--:              
                  =+++++*++:=:.               
                  :=++++++=--..               
                     .......                  
                                              
'@
    )
}

function Set-BlackWhiteTheme {
    try {
        $Host.UI.RawUI.BackgroundColor = "Black"
        $Host.UI.RawUI.ForegroundColor = "White"
    }
    catch {
        $null = $_
    }
}

function Show-SplashScreen {
    if ($Script:SkipSplash) {
        return
    }

    Set-BlackWhiteTheme
    try { $Host.UI.RawUI.CursorSize = 0 } catch { $null = $_ }
    Clear-Host

    $frames  = Get-SkullFrames
    $frameW  = 46
    $frameH  = 20
    $winW    = Get-ConsoleWidth
    $winH    = 30
    try { $winH = $Host.UI.RawUI.WindowSize.Height } catch { $null = $_ }

    $padLeft = [math]::Max(0, [math]::Floor(($winW - $frameW) / 2))
    $padStr  = " " * $padLeft
    $topPad  = [math]::Max(1, [math]::Floor(($winH - $frameH - 5) / 2))
    $title   = "E N E S E H S   //   W I N D O W S   O P T I M I Z E R   v{0}" -f $Script:Version
    $sub     = "Trust, Safety & Modern Win11 Essentials"

    # Full smooth 360-degree rotation (plus closing front frame)
    $useCursorPos = $true
    try {
        [void][System.Console]::SetCursorPosition(0, 0)
    }
    catch {
        $useCursorPos = $false
    }

    $totalSteps = $frames.Count + 1
    for ($step = 0; $step -lt $totalSteps; $step++) {
        $f = $frames[$step % $frames.Count]
        $sb = New-Object System.Text.StringBuilder
        for ($r = 0; $r -lt $topPad; $r++) {
            [void]$sb.AppendLine()
        }
        foreach ($line in ($f -split "`r?`n")) {
            [void]$sb.Append($padStr)
            [void]$sb.AppendLine($line)
        }
        [void]$sb.AppendLine()
        $tPad = [math]::Max(0, [math]::Floor(($winW - $title.Length) / 2))
        [void]$sb.Append((" " * $tPad))
        [void]$sb.AppendLine($title)
        $sPad = [math]::Max(0, [math]::Floor(($winW - $sub.Length) / 2))
        [void]$sb.Append((" " * $sPad))
        [void]$sb.Append($sub)

        if ($useCursorPos) {
            try { [System.Console]::SetCursorPosition(0, 0) } catch { Clear-Host }
        }
        else {
            Clear-Host
        }

        Write-Host $sb.ToString() -ForegroundColor White -BackgroundColor Black -NoNewline
        Start-Sleep -Milliseconds 55
    }

    Start-Sleep -Milliseconds 300
    try { $Host.UI.RawUI.CursorSize = 25 } catch { $null = $_ }
    Clear-Host
}

function Show-Banner {
    Set-BlackWhiteTheme
    Clear-Host
    Write-Host ""

    $bannerLines = @(
        '  ______ _   _ ______  _____ ______ _    _  _____ ',
        ' |  ____| \ | |  ____|/ ____|  ____| |  | |/ ____|',
        ' | |__  |  \| | |__  | (___ | |__  | |__| | (___  ',
        ' |  __| | . ` |  __|  \___ \|  __| |  __  |\___ \ ',
        ' | |____| |\  | |____ ____) | |____| |  | |____) |',
        ' |______|_| \_|______|_____/|______|_|  |_|_____/ ',
        '',
        'W I N D O W S   O P T I M I Z E R'
    )
    foreach ($line in $bannerLines) {
        Write-Centered $line -ForegroundColor White
    }

    Write-Host ""
    Write-Centered ("v{0}  |  by Enesehs  |  enesehs.dev" -f $Script:Version) -ForegroundColor White

    if ($Script:SystemInfo) {
        $adminTag = if ($Script:SystemInfo.IsAdmin) { "Admin" } else { "Standard User" }
        $sysLine  = "{0}  |  RAM: {1}/{2} GB  |  {3} {4} GB free  |  {5}" -f `
            $Script:SystemInfo.ShortLabel,
            $Script:SystemInfo.UsedRamGB,
            $Script:SystemInfo.TotalRamGB,
            $Script:SystemInfo.SystemDrive,
            $Script:SystemInfo.FreeDiskGB,
            $adminTag
        Write-Centered $sysLine -ForegroundColor Gray
    }
    if ($Script:IsCrossAccountElevation) {
        Write-Centered ("{0} Cross-account UAC detected: HKCU (per-user) tweaks are blocked to protect the interactive user profile." -f $Script:GlyphWarn) -ForegroundColor Yellow
    }
    Write-Host ""
}

function Confirm-Action {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,
        [switch]$DefaultNo
    )

    $hint     = if ($DefaultNo) { "(y/N)" } else { "(Y/n)" }
    $response = (Read-Host ("{0} {1}" -f $Message, $hint)).Trim()

    if ([string]::IsNullOrEmpty($response)) {
        return (-not $DefaultNo)
    }

    if ($response -match "^(y|yes)$") { return $true }
    if ($response -match "^(n|no)$")  { return $false }
    return (-not $DefaultNo)
}

function Show-Progress {
    param(
        [string]$Activity,
        [string]$Status,
        [int]$Step,
        [int]$TotalSteps
    )

    $percent = if ($TotalSteps -gt 0) { [math]::Min(100, [math]::Round(($Step / $TotalSteps) * 100)) } else { 100 }
    Write-Progress -Activity $Activity -Status ("{0} ({1}/{2})" -f $Status, $Step, $TotalSteps) -PercentComplete $percent
}

function Show-Summary {
    Write-Host ""
    $inner = 64
    Write-BoxTop -InnerWidth $inner -Color Cyan
    Write-BoxTitle -Title "OPERATION SUMMARY" -InnerWidth $inner -BorderColor Cyan -TitleColor Cyan
    Write-BoxDivider -InnerWidth $inner -Color Cyan

    foreach ($item in $Script:Results) {
        $statusColor = switch ($item.Status) {
            "Success" { "Green" }
            "Warning" { "Yellow" }
            "Skipped" { "DarkGray" }
            default   { "Red" }
        }
        $icon = switch ($item.Status) {
            "Success" { $Script:GlyphCheck }
            "Warning" { $Script:GlyphWarn }
            "Skipped" { "-" }
            default   { $Script:GlyphCross }
        }

        $badgeText = "{0} ({1})" -f $item.Status, $item.Duration
        Write-BoxRow -Text ("{0} {1}" -f $icon, $item.Operation) -Badge $badgeText -BadgeColor $statusColor -TextColor White -BorderColor Cyan -InnerWidth $inner
    }

    Write-BoxDivider -InnerWidth $inner -Color Cyan
    $totals = "Successful: {0}  |  Warnings: {1}  |  Failed: {2}" -f $Script:SuccessCount, $Script:WarningCount, $Script:ErrorCount
    Write-BoxRow -Text $totals -TextColor White -BorderColor Cyan -InnerWidth $inner
    Write-BoxBottom -InnerWidth $inner -Color Cyan

    Write-Host ""
    Write-Centered ("Log saved to: {0}" -f $Script:LogPath) -ForegroundColor DarkGray
}

function Wait-KeyPress {
    Write-Host "`nPress any key to continue..." -ForegroundColor DarkGray
    try {
        $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
    }
    catch {
        $null = Read-Host "Press Enter to continue"
    }
}

function Read-MultiSelection {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$InputText,
        [Parameter(Mandatory = $true)]
        [int]$MaxIndex,
        [int[]]$SafeIndices = @()
    )

    $trimmed = $InputText.Trim()
    if ([string]::IsNullOrEmpty($trimmed) -or $trimmed -eq "0") {
        return [PSCustomObject]@{
            Cancelled     = $true
            Indices       = @()
            InvalidTokens = @()
        }
    }

    $lower = $trimmed.ToLowerInvariant()
    if ($lower -eq "all" -or $lower -eq "a") {
        $all = if ($MaxIndex -ge 1) { @(1..$MaxIndex) } else { @() }
        return [PSCustomObject]@{
            Cancelled     = $false
            Indices       = $all
            InvalidTokens = @()
        }
    }

    if ($lower -eq "safe" -or $lower -eq "s") {
        $safeValid = @($SafeIndices | Where-Object { $_ -ge 1 -and $_ -le $MaxIndex } | Sort-Object -Unique)
        return [PSCustomObject]@{
            Cancelled     = $false
            Indices       = $safeValid
            InvalidTokens = @()
        }
    }

    $selected = New-Object System.Collections.Generic.List[int]
    $invalid  = New-Object System.Collections.Generic.List[string]

    foreach ($rawToken in ($trimmed -split "[,\s]+")) {
        $token = $rawToken.Trim()
        if ([string]::IsNullOrEmpty($token)) { continue }

        if ($token -match "^(\d+)-(\d+)$") {
            $start = [int]$Matches[1]
            $end   = [int]$Matches[2]
            if ($start -ge 1 -and $end -ge $start -and $end -le $MaxIndex) {
                for ($n = $start; $n -le $end; $n++) {
                    if (-not $selected.Contains($n)) { $selected.Add($n) }
                }
            }
            else {
                $invalid.Add($token)
            }
        }
        elseif ($token -match "^\d+$") {
            $num = [int]$token
            if ($num -ge 1 -and $num -le $MaxIndex) {
                if (-not $selected.Contains($num)) { $selected.Add($num) }
            }
            else {
                $invalid.Add($token)
            }
        }
        else {
            $invalid.Add($token)
        }
    }

    $sorted = @($selected.ToArray() | Sort-Object -Unique)
    return [PSCustomObject]@{
        Cancelled     = $false
        Indices       = $sorted
        InvalidTokens = @($invalid.ToArray())
    }
}
