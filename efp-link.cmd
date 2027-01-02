<# : This first part is for Windows (cmd). It starts PowerShell on the rest of this file, for this run only.
@echo off
set "EFP_SELF=%~f0"
if not "%EFP_CONHOST%"=="1" (set "EFP_CONHOST=1" & start "EFP Link" conhost.exe cmd /c "%~f0" & exit /b)
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([ScriptBlock]::Create((Get-Content -LiteralPath '%~f0' -Raw)))"
exit /b
#>
# EVE Frontier Planner - EFP Link (live)
# https://evefrontierplanner.com
#
# Keeps the planner and the map up to date while you play. It runs next to the game and:
#   - asks your game, through CCP's own Ghost Protocol companion (ghostprotocol.exe, part
#     of the game), for your ship, its cargo, the system you are in and what is in it,
#   - listens for game events (you jumped, docked, finished a warp, a scan or an industry
#     job) and reads again when something changes,
#   - hands the latest reading ONLY to your own browser, at http://127.0.0.1:47615.
#     No game data is sent over the internet. EFP Link only fetches evefrontierplanner.com's version number (to offer
#     updates) and, on the PvP tab, the public tribe of pilots near you (Sui's public GraphQL and CCP's World API, which
#     only see the pilot ids looked up), and CCP's public list of game types for the Industry folders, and
#     a pilot name you type into Find pilot by name (CCP's public character search). Only evefrontierplanner.com pages (and the
#     planner pages saved on this PC) may read it.
#
# Reading uses the same read-only "observe" pairing as the cargo helper (program name
# "EFP Planner Reader"), and only ever calls the reads listed in $Reads below.
#
# Exploring (optional, off until you start it from the map): a second program, "EFP Planner
# Pilot", paired separately with 'observe', 'nav' and 'ship'. It can only plot, commit and abort
# a cast, stop the ship, fly the last few km to a stargate and jump through it (Travel, along your
# route on the map): never weapons, cargo, wallet or chat, never a player's gate that charges your
# wallet, and no other module or ship command (see $PilotCmds, checked before anything is sent).
# It never answers the game's questions (a dormant gate's "jump anyway?"): it stops and lets you.
#
# Deliveries (optional, off until you start them from the planner's Logistics): a third program, "EFP Planner
# Courier", paired separately with 'observe', 'nav', 'ship' and 'cargo' (no wallet). It flies the courier between
# the hub and the factory you saved and docks at each. At the hub it takes whole stacks of the run's item types
# from the dock's Cargo Access hold (never more than the list says); the game gives programs no way to put items
# into an assembly, so for the rest it waits while you move the items, and carries on once your hold shows it.
# Nothing else that 'cargo' allows (trading, buying, jettison) is ever sent: see $CourierCmds and $XferCmds.
#
# Mining (optional, off until you start it from the map): a fourth program, "EFP Planner Miner", paired with
# 'observe', 'nav', 'ship', 'industry' and 'cargo' (no wallet). It casts to the site or rift you picked, fires
# your mining lasers (or the Crude Matter Extractor at a rift), reels in ore that drops beside the rock, and when
# the hold is full flies to the hub you picked, docks and waits while you move the ore in (see $MinerCmds). It only
# runs while you've started it from the map, and stops on its own if another ship comes
# near, your ship takes damage, or you press Stop on the map (closing this window also stops it).
#
# Events are also written to efp_link_log.jsonl in your EFP Link folder (C:\Users\<you>\EFP Link), so you can see
# what the game reports. Keep that file to yourself: it holds your locations.
#
# Run it: double-click efp-link.cmd. Leave the window open while you play; close it to stop.

$ErrorActionPreference = 'Stop'
trap { Write-Host ''; Write-Host "Something went wrong: $_" -ForegroundColor Red; Write-Host ($_.InvocationInfo.PositionMessage) -ForegroundColor DarkGray; Read-Host 'Press Enter to close' | Out-Null; exit 1 }
$Version = 8
$Build = '8.87'   # shown in the panel and the console: raise it with every change you hand out
$UpdVerUrl = 'https://evefrontierplanner.com/efp-link-version.json'; $UpdCmdUrl = 'https://evefrontierplanner.com/efp-link.cmd'
# Updates are signed on the maker's PC (a key Windows keeps there, which can't be copied out). The Update button only
# installs a download whose signature matches this public key, so a hacked website or repo can't push a bad copy.
# Two keys from 8.87: the new PC's (signs from 8.88 on) and the laptop's (signed up to 8.87). Either one is trusted.
$UpdPubKeys = @('RUNTMSAAAAA3YZHKtBfjTjtJ1kcdHGT7550lmUeGo011XR2nVxG3wppXZejvIb7iEOdxRprzyy0Cg9WYVABuETCDBsnMVI3N', 'RUNTMSAAAABh9gQsc2uzEFb72riUPhdLkn54yGrKylrUsMZFAjttZ1CKfi3QqmRlZYpz4oYQw8/X1mgxOYUvgbilCLdQbrvo')
$UpdPubKey = $UpdPubKeys[0]
$Program = 'EFP Planner Reader'
$PilotProgram = 'EFP Planner Pilot'; $PilotScopes = 'observe,nav,ship'   # ship: only for cast_abort (cancelling a cast)
$PilotCmds = @('cast_plot', 'cast_commit', 'cast_abort', 'stop', 'fly_to', 'jump', 'add_waypoint', 'remove_waypoint', 'charge_torches', 'deploy_cast')   # the only things the pilot may ever send (fly_to: the last km to a gate; jump: a stargate; waypoints: a straight-line cast needs the system on your route; Torches: a laid cast when the ship lacks spare power for one to another system)
$CourierProgram = 'EFP Planner Courier'; $CourierScopes = 'observe,nav,ship,cargo'
$CourierCmds = @('cast_plot', 'cast_commit', 'cast_abort', 'stop', 'fly_to', 'jump', 'dock', 'undock', 'loot')   # flying, as the pilot, plus docking (the bases, the panel's Dock) and Loot all from the panel
$MinerProgram = 'EFP Planner Miner'; $MinerScopes = 'observe,nav,ship,industry,cargo,wallet'   # wallet: only to put the ore it mined into your hub's storage (a signed move), see Miner-Store
$MinerCmds = @('cast_plot', 'cast_commit', 'cast_abort', 'stop', 'fly_to', 'jump', 'dock', 'undock', 'start_mining', 'stop_mining', 'aim_mining', 'take', 'put_in_storage')   # flying, docking, the mining beams, reeling in dropped ore
$XferCmds = @('take_from_dock')         # only through Courier-Xfer: the hub's Cargo Access hold, the run's items, no more than the list
$Busy = @('pairing', 'next', 'moving', 'reading', 'travel', 'tr-cast', 'tr-close', 'tr-jump', 'tr-hand', 'dl-xfer', 'mn-mine', 'go-step')
$Port = 47615
$Reads = @('list_sections', 'list_modules', 'get_beam_state', 'get_ship_state', 'list_cargo', 'get_map_info', 'list_known_systems', 'get_system_map', 'list_nearby', 'list_sites', 'list_signatures', 'list_landmarks', 'get_vitals', 'available_commands', 'describe_command', 'list_cast_targets', 'get_cast_status', 'get_cast_quote', 'get_dock_status', 'get_dock_services', 'list_dock_hold', 'list_storage', 'list_container', 'get_berth', 'list_dock_ports', 'list_ships', 'list_industry', 'get_structure_details', 'get_structure_chain', 'get_view', 'list_visible_structures', 'list_my_structures', 'list_overview', 'list_game_messages', 'get_jump_drive_range', 'get_direction', 'list_targets', 'list_abilities', 'get_tribe', 'show_info')
$PerItem = 'show_info'
$Allowed = @('https://evefrontierplanner.com', 'https://www.evefrontierplanner.com', 'null')   # 'null' = planner pages opened from this PC
$PilotFrom = @('https://evefrontierplanner.com', 'https://www.evefrontierplanner.com', 'null')    # pages that may start or stop exploring
# events that mean "read again" (and how soon, in seconds)
$Triggers = @{ jumped = 3; dock_changed = 2; warp_finished = 2; cast_arrived = 2; came_to_rest = 4; scan_finished = 1; industry_job_ready = 2; ship_lost = 3 }   # object_added / object_removed (passing ships, wrecks) don't trigger reads: they come and go constantly

function Say($t, $c = 'Gray') { $line = "[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss'), $t; Write-Host $line -ForegroundColor $c; if ($null -ne $script:plog) { Panel-Log $line; Panel-Pump } }

# ---- find ghostprotocol.exe (same search as the cargo helper)
function Find-Gp {
    if ($env:EFP_GP_EXE -and (Test-Path $env:EFP_GP_EXE)) { return $env:EFP_GP_EXE }
    # the launcher installs to C:\Fenris Creations\EVE Frontier now (C:\CCP\EVE Frontier before)
    foreach ($std in @("$env:SystemDrive\Fenris Creations\EVE Frontier\stillness\bin64\ghostprotocol.exe", "$env:SystemDrive\CCP\EVE Frontier\stillness\bin64\ghostprotocol.exe")) { if (Test-Path $std) { return $std } }
    $cands = @()
    foreach ($d in @("$env:SystemDrive\Fenris Creations", "${env:ProgramFiles}\Fenris Creations", "$env:LOCALAPPDATA\Fenris Creations", "$env:SystemDrive\CCP", "${env:ProgramFiles}\CCP", "${env:ProgramFiles(x86)}\CCP", "$env:LOCALAPPDATA\CCP")) {
        if ($d -and (Test-Path $d)) { $cands += Get-ChildItem -Path $d -Filter ghostprotocol.exe -Recurse -ErrorAction SilentlyContinue -Depth 5 }
    }
    foreach ($s in @("${env:ProgramFiles(x86)}\Steam\steamapps\common", "${env:ProgramFiles}\Steam\steamapps\common")) {
        if ($s -and (Test-Path $s)) { $cands += Get-ChildItem -Path $s -Filter ghostprotocol.exe -Recurse -ErrorAction SilentlyContinue -Depth 6 }
    }
    $live = $cands | Where-Object { $_.FullName -match 'stillness' } | Select-Object -First 1
    if (-not $live) { $live = $cands | Select-Object -First 1 }
    if ($live) { return $live.FullName }
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'Find ghostprotocol.exe (in your EVE Frontier folder, under bin64)'
    $dlg.Filter = 'ghostprotocol.exe|ghostprotocol.exe'
    if ($dlg.ShowDialog() -eq 'OK') { return $dlg.FileName }
    return $null
}

# ---- the companion's MCP mode over stdin/stdout, kept open: one connection per paired program
function New-Conn($prog) { return @{ proc = $null; nid = 0; prog = $prog; task = $null } }
$script:rc = New-Conn $Program      # reads (observe)
$script:pc = New-Conn $PilotProgram # pilot (observe + nav), only once you start exploring
$script:cc = New-Conn $CourierProgram # courier (adds cargo), only once you start deliveries
$script:mc = New-Conn $MinerProgram   # miner (adds industry), only once you start mining
function Conn-Start($c) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:exe
    $psi.Arguments = "mcp --program `"$($c.prog)`" --character `"$script:char`" --meta"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $c.task = $null
    $c.proc = [System.Diagnostics.Process]::Start($psi)
    $c.proc.StandardInput.AutoFlush = $true
    $c.err = $c.proc.StandardError.ReadToEndAsync()   # keep stderr drained (and kept, to explain a failed start)
    $init = Conn-Rpc $c 'initialize' @{ protocolVersion = '2025-06-18'; capabilities = @{}; clientInfo = @{ name = 'efp-link'; version = "$Version" } }
    if ($init.error) {
        $why = ''; try { if (-not $c.proc.HasExited) { $c.proc.Kill() }; if ($c.err.Wait(2000)) { $why = ($c.err.Result -replace '\s+', ' ').Trim() } } catch {}
        $c.proc = $null; $c.task = $null
        throw "The companion didn't start: $($init.error)$(if ($why) { " - it said: $($why.Substring(0, [math]::Min(300, $why.Length)))" })" }
    Conn-Rpc $c 'notifications/initialized' $null -Notify | Out-Null
    Conn-Tool $c 'use_character' @{ character = $script:char } | Out-Null
}
function Conn-Stop($c) { $c.task = $null; try { if ($c.proc) { $c.proc.StandardInput.Close(); if (-not $c.proc.HasExited) { $c.proc.Kill() } } } catch {}; $c.proc = $null }
function Conn-Rpc($c, $method, $params, [switch]$Notify) {
    $msg = [ordered]@{ jsonrpc = '2.0'; method = $method }
    if ($null -ne $params) { $msg.params = $params }
    if (-not $Notify) { $c.nid++; $msg.id = $c.nid }
    $c.proc.StandardInput.WriteLine(($msg | ConvertTo-Json -Depth 20 -Compress))
    if ($Notify) { return $null }
    $deadline = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $deadline) {
        if (-not $c.task) { $c.task = $c.proc.StandardOutput.ReadLineAsync() }   # a read still waiting from before is reused
        $task = $c.task
        $waited = 0; while (-not $task.Wait(150)) { $waited += 150; if ($waited -ge 30000) { break }; Serve-Pending }
        if (-not $task.IsCompleted) { break }
        $c.task = $null
        $line = $task.Result
        if ($null -eq $line) { break }
        if (-not $line.Trim()) { continue }
        try { $m = $line | ConvertFrom-Json } catch { continue }
        if ($m.id -eq $c.nid) { return $m }
    }
    return [pscustomobject]@{ error = 'no answer from the companion' }
}
function Conn-Tool($c, $name, $arguments) {
    $r = Conn-Rpc $c 'tools/call' @{ name = $name; arguments = $arguments }
    $out = @(); $ok = -not $r.error
    if ($r.result) {
        if ($r.result.isError) { $ok = $false }
        foreach ($x in $r.result.content) { if ($x.type -eq 'text') { try { $out += ($x.text | ConvertFrom-Json) } catch { $out += $x.text } } }
        if ($r.result.structuredContent) { $out += $r.result.structuredContent }
    }
    return [ordered]@{ ok = $ok; error = $r.error; data = $out }
}
function Start-Mcp { Conn-Start $script:rc }
function Stop-Mcp { Conn-Stop $script:rc }
function Call-Tool($name, $arguments) { return Conn-Tool $script:rc $name $arguments }
function Read-One($name, $params = @{}) {
    if ($Reads -notcontains $name -and $name -ne $PerItem -and $name -ne $RockRead) { throw "refusing $name" }   # hard stop: reads only
    if (-not $script:rc.proc -or $script:rc.proc.HasExited) { Start-Mcp }
    $r = Call-Tool 'call_command' @{ name = $name; params = $params }
    if ($r.error -and "$($r.error)" -match 'no answer') { Stop-Mcp }
    return $r
}


# ---- taller rock and PvP lists (Settings > List height): the list grows, and everything under it in its tab moves down by as much
function List-Heights {
    try { $P = $script:panel.Tag; $ex = @(0, 90, 190, 320)[[math]::Max(0, [math]::Min(3, $P.gListH.SelectedIndex))]
        foreach ($pair in @(@($P.mRocks, 90), @($P.pList, 118))) { $lv = $pair[0]; if (-not $lv) { continue }; $want = [int]$pair[1] + $ex; $dh = $want - $lv.Height; if ($dh -eq 0) { continue }
            $bot = $lv.Top + $lv.Height; $pg = $lv.Parent; $pg.AutoScroll = $true
            foreach ($c in @($pg.Controls)) { if ($c -ne $lv -and $c.Top -ge $bot - 2) { $c.Top += $dh } }
            $lv.Height = $want } } catch {}
}

# ---- the ship you fly, for the website's fitter: its sections (types and joins) and modules (where each sits), all observe-only reads.
# Kept in memory for the website (GET /ship) and saved to EFP Link\efp_ship_dump.json.
function Ports-Keep($lp) {   # keep your ship's Section ports from a list_dock_ports reading (the connect lane), for Ship-Dump
    try { $ps = New-Object System.Collections.ArrayList
        foreach ($L in @(@(@($lp.data)[0]).lanes)) { if ([string]$L.kind -ne 'connect') { continue }; foreach ($p in @($L.ship_ports)) { if ($p -and $p.port -and $p.position) { [void]$ps.Add([ordered]@{ port = @($p.port); position = @($p.position); facing = [string]$p.facing }) } } }
        if ($ps.Count) { ConvertTo-Json -Depth 6 -InputObject ([ordered]@{ when = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); ports = [object[]]$ps }) | Set-Content -LiteralPath (Join-Path $dl 'efp_ship_ports.json') -Encoding UTF8 } } catch {}
}
function Ship-Dump {
    $sec = Read-One 'list_sections' @{}; if (-not $sec.ok) { return @{ ok = $false; why = (Ind-Err $sec) } }
    $mod = Read-One 'list_modules' @{}; if (-not $mod.ok) { return @{ ok = $false; why = (Ind-Err $mod) } }
    $st = Read-One 'get_ship_state' @{}; $s0 = $null; try { $s0 = @($st.data)[0] } catch {}; $sd = @($sec.data)[0]; $md = @($mod.data)[0]
    $o = [ordered]@{ ok = $true; when = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); ship = $(if ($s0 -and $s0.ship_name) { [string]$s0.ship_name } else { 'My ship' }); type = $(if ($s0) { [string]$s0.type_name }); sections = @($sd.sections); modules = @($md.modules); exterior_limit = $sd.exterior_limit }
    # the ship's free join points (Section ports: [section id, connector], position in metres from the ship's origin, y up) turn each
    # section the right way in the fitter. The game lists them only against a Creation within 250 m, so read them now if one is near,
    # else use the last reading (efp_ship_ports.json), keeping only ports of sections the ship still has
    try { $near = @(Near-Objects | Where-Object { $_ -and [double]$_.distance -lt 250 -and ([string]$_.group_name -match 'Modular|Assembly|Station|Docking' -or [string]$_.category_name -eq 'Structure') -and -not (Is-Site $_) } | Sort-Object { [double]$_.distance })
        foreach ($n in ($near | Select-Object -First 3)) { $lp = Read-One 'list_dock_ports' @{ ball_id = [string]$n.ball_id }; if ($lp.ok) { Ports-Keep $lp; break } } } catch {}
    # no reading of our own yet: an older docking-port reading (Downloads or this folder) has them too
    $pf = Join-Path $dl 'efp_ship_ports.json'
    if (-not (Test-Path -LiteralPath $pf)) { foreach ($od in @((Join-Path $dl 'efp_dock_ports.json'), (Join-Path $oldDl 'efp_dock_ports.json'))) { try { if (Test-Path -LiteralPath $od) { $oj = Get-Content -LiteralPath $od -Raw -Encoding UTF8 | ConvertFrom-Json; if ($oj.ok) { Ports-Keep $oj; if (Test-Path -LiteralPath $pf) { break } } } } catch {} } }
    $ids = @{}; foreach ($x in @($sd.sections)) { $ids[[string]$x.section_id] = 1 }
    $pk = @(); try { $f = Join-Path $dl 'efp_ship_ports.json'; if (Test-Path -LiteralPath $f) { $pj = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json; $pk = @(@($pj.ports) | Where-Object { $_ -and $ids.ContainsKey([string]@($_.port)[0]) }) } } catch {}
    $o.ports = $pk
    $script:shipDump = $o
    try { ConvertTo-Json -InputObject $o -Depth 12 | Set-Content -LiteralPath (Join-Path $dl 'efp_ship_dump.json') -Encoding UTF8 } catch {}
    return $o
}

# ---- what the asteroids near your ship hold (read-only get_rock_analysis: never mines)
$RockRead = 'get_rock_analysis'
function Read-Rocks($nearby) {
    $out = @()
    if (-not $nearby -or -not $nearby.ok) { return $out }
    # real asteroids only (not loose regolith chunks or debris), up to 2,000 km: the game loads a rock's insides only when you are close,
    # so a rock further than 250 km is listed (name, kind, distance) without an analysis, marked too_far
    $objs = @(@($nearby.data[0].objects) | Where-Object { $_.category_name -eq 'Asteroid' -and $_.group_name -eq 'Asteroid' -and $_.distance -le 2000000 } | Sort-Object { [double]$_.distance } | Select-Object -First 25)
    foreach ($o in $objs) {
        $bid = 0L; if (-not [long]::TryParse([string]$o.ball_id, [ref]$bid)) { continue }
        if ([double]$o.distance -gt 250000) { $out += [ordered]@{ ball_id = [string]$o.ball_id; item_id = [string]$o.item_id; name = $o.name; type_name = $o.type_name; type_id = $o.type_id; distance = $o.distance; ok = $false; data = @([ordered]@{ error = 'too_far' }) }; continue }
        $r = Read-One $RockRead @{ ball_id = $bid }
        if (-not $r.ok -and ([string]($r | ConvertTo-Json -Depth 4 -Compress)) -match 'not_a_rock|no composite rock') { $r = @{ ok = $false; data = @([ordered]@{ error = 'too_far' }) } }
        $out += [ordered]@{ ball_id = [string]$o.ball_id; item_id = [string]$o.item_id; name = $o.name; type_name = $o.type_name; type_id = $o.type_id; distance = $o.distance; ok = $r.ok; data = $r.data }
        Start-Sleep -Milliseconds 150
    }
    return $out
}

# ---- docked: the host's dock status, services and hold (all observe-only). The first time at a new host the raw
# answers (and the game's own description of each command) are saved to efp_dock_dump.json in the EFP Link folder.
function Find-Stacks($x, $depth = 0) {   # every {item_id, type_id, quantity} in an answer, wherever the game nests it
    $out = @(); if ($null -eq $x -or $depth -gt 6) { return $out }
    if ($x -is [System.Collections.IEnumerable] -and $x -isnot [string] -and $x -isnot [System.Collections.IDictionary] -and $x -isnot [pscustomobject]) { foreach ($y in $x) { $out += @(Find-Stacks $y ($depth + 1)) }; return $out }
    if ($x -is [pscustomobject]) {
        if ($x.PSObject.Properties['type_id'] -and $x.PSObject.Properties['quantity']) { return @($x) }
        foreach ($p in $x.PSObject.Properties) { if ($p.Value -is [System.Collections.IEnumerable] -or $p.Value -is [pscustomobject]) { $out += @(Find-Stacks $p.Value ($depth + 1)) } }
    }
    return $out
}
function Is-Docked {
    $s = $null; try { $s = $script:reads['get_ship_state'].data[0] } catch {}
    if (-not $s) { return $false }
    foreach ($k in @('berthed', 'docked', 'is_docked')) { if ($s.PSObject.Properties[$k] -and $s.$k) { return $true } }
    foreach ($k in @('berth_host_id', 'dock_host_id', 'docked_at', 'station_id')) { if ($s.PSObject.Properties[$k] -and $s.$k) { return $true } }
    return ($s.PSObject.Properties['in_space'] -and $s.in_space -eq $false)
}
function Dock-Says($r) {   # what get_dock_status says: $true docked, $false not docked, $null can't tell
    if (-not $r -or -not $r.ok) { return $false }
    $d = $null; try { $d = @($r.data)[0] } catch {}
    if ($null -eq $d) { return $false }
    foreach ($k in @('docked', 'is_docked', 'berthed', 'attached', 'clamped')) { if ($d.PSObject.Properties[$k]) { return [bool]$d.$k } }
    foreach ($k in @('host_id', 'host', 'berth_host_id', 'port_id', 'docked_to', 'host_name')) { if ($d.PSObject.Properties[$k]) { return [bool]$d.$k } }
    return $null
}
# ---- docking at a docking port, never a "Connect": left to itself the game's F can pick the connect lane (Section
# ports: a merge). So read the ports (list_dock_ports), and pin a ready pair in the dock lane (your Docking Clamp and the
# target's berth), else the quay lane. No such pair: don't dock at all. The raw answer is saved to EFP Link\efp_dock_ports.json.
function Dock-Walk($o, $path, $lane, $out) {
    if ($null -eq $o) { return }
    if ($o -is [System.Array]) { $i = 0; foreach ($x in $o) { Dock-Walk $x "$path[$i]" $lane $out; $i++ }; return }
    if ($o -isnot [System.Management.Automation.PSCustomObject]) { return }
    $ln = $lane; foreach ($k in @('lane', 'kind', 'name', 'type')) { $v = [string]$o.$k; if ($v -match '^(dock|quay|connect)') { $ln = $Matches[1] } }
    $sec = $null; $con = $null
    if ($null -ne $o.section_id -and $null -ne $o.connector_id) { $sec = [string]$o.section_id; $con = [string]$o.connector_id }
    elseif ($o.port -and @($o.port).Count -eq 2) { $sec = [string]@($o.port)[0]; $con = [string]@($o.port)[1] }
    if ($null -ne $sec) { $side = "$path $([string]$o.side) $([string]$o.owner) $([string]$o.whose)".ToLower()
        $sd = $(if ($side -match 'ship|your|mine|own') { 'ship' } elseif ($side -match 'target|their|berth|host|creation') { 'target' } else { '' })
        $lnp = $ln; if (-not $lnp -and $path -match '(dock|quay|connect)') { $lnp = $Matches[1] }
        [void]$out.Add([pscustomobject]@{ lane = $lnp; side = $sd; port = @([int64]$sec, [int64]$con); mark = [string]$o.mark; facing = [string]$o.facing }); return }
    foreach ($pr in $o.PSObject.Properties) { $nl = $ln; if ($pr.Name -match '^(dock|quay|connect)') { $nl = $Matches[1] }; Dock-Walk $pr.Value "$path.$($pr.Name)" $nl $out }
}
function Dock-At($ball, $name) {
    $lp = Read-One 'list_dock_ports' @{ ball_id = [string]$ball }
    try { ConvertTo-Json -InputObject $lp -Depth 20 | Set-Content -LiteralPath (Join-Path $dl 'efp_dock_ports.json') -Encoding UTF8 } catch {}
    if ($lp.ok) { Ports-Keep $lp }
    if (-not $lp.ok) { return @{ ok = $false; why = "the game didn't list its ports ($(Cmd-Why $lp))" } }
    $all = New-Object System.Collections.ArrayList; Dock-Walk (@($lp.data)[0]) '' '' $all
    $tried = 0; $last = ''
    foreach ($ln in @('dock', 'quay')) {
        $ok = @($all | Where-Object { $_.lane -eq $ln -and ($_.mark -eq '' -or $_.mark -eq 'ready') })
        $sh = @($ok | Where-Object { $_.side -eq 'ship' }); $tg = @($ok | Where-Object { $_.side -eq 'target' })
        foreach ($a in $sh) { foreach ($b in $tg) { if ($tried -ge 8) { break }; $tried++
            $r = Pilot-Cmd 'dock' @{ ball_id = [string]$ball; ship_port = @($a.port); target_port = @($b.port) }
            if ($r.ok) { Pilot-Log "Docking at $name on a docking port ($ln lane)" 'DarkGray'; return @{ ok = $true } }
            $last = Cmd-Why $r } }
    }
    $nDock = @($all | Where-Object { $_.lane -in @('dock', 'quay') }).Count; $nOff = @($all | Where-Object { $_.lane -in @('dock', 'quay') -and $_.mark -eq 'offline' }).Count
    if ($last) { return @{ ok = $false; why = "no docking-port pair would close ($last)" } }
    # ports listed but which side is whose wasn't readable: let the game pick only when it has no Connect ports to pick instead
    if ($nDock -and -not $tried -and -not @($all | Where-Object { $_.lane -eq 'connect' }).Count) { $r = Pilot-Cmd 'dock' @{ ball_id = [string]$ball }; if ($r.ok) { return @{ ok = $true } }; return @{ ok = $false; why = (Cmd-Why $r) } }
    if ($nOff) { return @{ ok = $false; why = 'its docking port or your Docking Clamp is offline (bring the clamp online)' } }
    if (-not $nDock) { return @{ ok = $false; why = "it has no docking port for your ship, only Connect (a merge), which EFP Link won't do. Saved what the game said to EFP Link\efp_dock_ports.json" } }
    return @{ ok = $false; why = "no free docking-port pair (saved what the game said to EFP Link\efp_dock_ports.json)" }
}
function Read-Dock {
    # docking clamps hold you to another ship while you stay in space, so ask the game every time instead of guessing from the ship state
    $st = Read-One 'get_dock_status' @{}
    $says = Dock-Says $st; $docked = (Is-Docked) -or ($says -eq $true) -or ($null -eq $says -and $st.ok)
    if ($docked -and -not $script:dockDumped) {   # once per dock: the raw answers and the game's description of each command, so the website can be fitted to them
        $script:dockDumped = $true
        try {
            $docs = [ordered]@{}; foreach ($n in @('get_dock_status', 'get_dock_services', 'list_dock_hold')) { try { $docs[$n] = (Call-Tool 'describe_command' @{ name = $n }) } catch {} }
            $dump = [ordered]@{ when = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); ship = $script:reads['get_ship_state']; dock_status = $st; dock_services = (Read-One 'get_dock_services' @{}); dock_hold = (Read-One 'list_dock_hold' @{}); docs = $docs }
            Set-Content -LiteralPath (Join-Path $dl 'efp_dock_dump.json') -Value ($dump | ConvertTo-Json -Depth 30) -Encoding UTF8
            Say "Saved what the game says about docking to EFP Link\efp_dock_dump.json" 'DarkGray'
        } catch {}
    }
    if (-not $docked) { foreach ($n in @('get_dock_status', 'get_dock_services', 'list_dock_hold', 'dock_host')) { if ($script:reads.Contains($n)) { $script:reads.Remove($n) } }; $script:dockKey = ''; return }
    $script:reads['get_dock_status'] = $st
    foreach ($n in @('get_dock_services', 'list_dock_hold')) { $script:reads[$n] = Read-One $n @{}; Start-Sleep -Milliseconds 120 }
    # the ship you're clamped to: the one right on top of you, and its record on chain (the website reads its modules and storage from there)
    $hs = $null; try { $ls = Read-One 'list_ships' @{ distance = 3000 }; if ($ls.ok) { $hs = @($ls.data[0].ships | Where-Object { [double]$_.distance -lt 60 } | Sort-Object { [double]$_.distance }) | Select-Object -First 1 } } catch {}
    if ($hs) {
        $bid = [string]$hs.ball_id
        if ($script:hostChainFor -ne $bid) { $script:hostChain = Read-One 'get_structure_chain' @{ ball_id = $bid }; $script:hostChainFor = $bid }
        $ch = $null; try { if ($script:hostChain.ok) { $ch = @($script:hostChain.data)[0] } } catch {}
        $script:reads['dock_host'] = [ordered]@{ ok = $true; data = @([ordered]@{ name = $hs.name; owner_name = $hs.owner_name; owner_id = $hs.owner_id; ball_id = $bid; type_name = $hs.type_name; object_id = $(if ($ch) { $ch.object_id } else { $null }); item_id = $(if ($ch) { [string]$ch.item_id } else { $null }); kind = $(if ($ch) { $ch.kind } else { $null }); inventories = $(if ($ch) { $ch.inventories } else { @() }) }) }
    } elseif ($script:reads.Contains('dock_host')) { $script:reads.Remove('dock_host') }
    $host1 = ''; try { $host1 = ($st.data | ConvertTo-Json -Depth 4 -Compress) + '|' + $(if ($hs) { [string]$hs.ball_id } else { '' }) } catch {}
    if ($host1 -ne $script:dockKey) {
        $script:dockKey = $host1
        $nh = @(Find-Stacks $script:reads['list_dock_hold'].data).Count
        Say ("Docked: {0} stack(s) in the host's hold{1}" -f $nh, $(if (-not $script:reads['list_dock_hold'].ok) { ' (' + (Cmd-Why $script:reads['list_dock_hold']) + ')' } else { '' })) 'DarkGray'
        try { Copy-Item -LiteralPath (Join-Path $dl 'efp_dock_dump.json') -Destination (Join-Path $dl 'efp_dock_dump_prev.json') -Force -ErrorAction SilentlyContinue } catch {}
        $script:dockDumped = $false   # a new dock: save its answers too
    }
}

# ---- the latest reading, in the same shape as the cargo helper's efp_cargo.json
$script:reads = [ordered]@{}; $script:info = @{}; $script:seq = 0; $script:events = New-Object System.Collections.ArrayList
$script:json = '{"ok":false,"why":"starting"}'; $script:cargoKey = ''; $script:sysKey = ''
$script:spots = $null
function Spots-File { return (Join-Path $dl 'efp_spots.json') }
# every saved spot as one flat list: Windows PowerShell hands a JSON array on as one item, which once nested the list inside itself
# (saved as {"value":[...],"Count":n}); this undoes that, so older files load whole again
function Spots-Flat($x, $depth = 0) { $out = @(); if ($null -eq $x -or $depth -gt 6) { return $out }
    if ($x -is [System.Collections.IEnumerable] -and $x -isnot [string] -and $x -isnot [pscustomobject]) { foreach ($y in $x) { $out += @(Spots-Flat $y ($depth + 1)) }; return $out }
    if ($x.PSObject.Properties['id'] -and $x.id -and $x.PSObject.Properties['m']) { return @($x) }
    if ($x.PSObject.Properties['value']) { return @(Spots-Flat $x.value ($depth + 1)) }
    return $out }
function Spots-Get { if ($null -eq $script:spots) { $script:spots = @(); try { if (Test-Path (Spots-File)) { $raw = Get-Content -LiteralPath (Spots-File) -Raw | ConvertFrom-Json; $script:spots = @(Spots-Flat $raw) } } catch {} }; return @($script:spots) }
function Spots-Save { $script:spots = @(Spots-Flat $script:spots); try { ConvertTo-Json -InputObject @($script:spots) -Depth 5 | Set-Content -LiteralPath (Spots-File) -Encoding UTF8 } catch {}; try { Publish } catch {} }
function Spot-Find($id) { return @(Spots-Get | Where-Object { [string]$_.id -eq [string]$id })[0] }
function Spot-Add($kind, $name, $sys, $pos, $ball) {
    if (-not $pos -or @($pos).Count -ne 3) { return $null }; $all = @(Spots-Get)
    # one hub per assembly: setting it again moves it
    if ($kind -eq 'hub' -and $ball) { $all = @($all | Where-Object { -not ($_.kind -eq 'hub' -and [string]$_.ball -eq [string]$ball) }) }
    $o = [pscustomobject]@{ id = ('s' + [DateTime]::UtcNow.Ticks.ToString('x')); kind = $kind; name = [string]$name; sys = [string]$sys; m = @($pos | ForEach-Object { [math]::Round([double]$_) }); ball = [string]$ball; at = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
    $script:spots = @($all) + @($o); Spots-Save; return $o
}
function Spot-Del($id) { $n0 = @(Spots-Get).Count; $script:spots = @(Spots-Get | Where-Object { [string]$_.id -ne [string]$id }); if ($script:spots.Count -eq $n0) { return $false }; Spots-Save; $script:sysListDue = $true; return $true }
function Publish {
    $script:seq++
    $state = [ordered]@{ ok = $true; link = $Version; build = $Build; seq = $script:seq; program = $Program; char = $script:char; when = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); cargoKey = $script:cargoKey; sysKey = $script:sysKey; events = @($script:events); pilot = (Pilot-Public); spots = @(Spots-Get); reads = $script:reads }
    $script:json = $state | ConvertTo-Json -Depth 30 -Compress
    Backlog-Add
}
function Refresh([switch]$All) {
    $ParamsOf = @{ list_known_systems = @{ limit = 25 }; list_nearby = @{ distance = 1e13 }; list_overview = @{ query = 'Rift'; limit = 50 } }   # the overview: resolved rifts (Rough Old Fissure...), which list_nearby leaves out
    $names = if ($All -or -not $script:reads.Contains('get_map_info')) { $Reads | Where-Object { $_ -notin @('list_game_messages', 'get_jump_drive_range', 'get_direction', 'list_targets', 'list_abilities', 'get_tribe', 'show_info', 'available_commands', 'describe_command', 'list_cast_targets', 'get_cast_status', 'get_cast_quote', 'get_dock_status', 'get_dock_services', 'list_dock_hold', 'list_storage', 'list_container', 'get_berth', 'list_dock_ports', 'list_ships', 'list_industry', 'get_structure_details', 'get_structure_chain', 'get_view', 'list_visible_structures', 'list_my_structures', 'list_sections') } } else { @('get_ship_state', 'list_cargo', 'get_map_info', 'list_nearby', 'list_signatures', 'list_landmarks', 'list_overview') }
    foreach ($n in $names) { $pp = $ParamsOf[$n]; if (-not $pp) { $pp = @{} }; $script:reads[$n] = Read-One $n $pp; Start-Sleep -Milliseconds 150 }
    $sysNow = ''; try { $sysNow = [string]$script:reads['get_map_info'].data[0].title } catch {}
    if ($sysNow -and $sysNow -ne $script:sysKey -and -not $All) {   # a new system: its makeup and the systems around it too
        foreach ($n in @('get_system_map', 'list_known_systems')) { $pp = $ParamsOf[$n]; if (-not $pp) { $pp = @{} }; $script:reads[$n] = Read-One $n $pp; Start-Sleep -Milliseconds 150 }
    }
    $pos = $null; try { $pos = @($script:reads['get_ship_state'].data[0].position) } catch {}
    $moved = (-not $script:rockPos) -or -not $pos -or $pos.Count -ne 3 -or ([math]::Sqrt([math]::Pow($pos[0] - $script:rockPos[0], 2) + [math]::Pow($pos[1] - $script:rockPos[1], 2) + [math]::Pow($pos[2] - $script:rockPos[2], 2)) -gt 20000)
    if ($All -or $moved -or $script:rockDue -or -not $script:rockAt -or ((Get-Date) - $script:rockAt).TotalMinutes -ge 5 -or $script:pl.state -eq 'reading') {
        $script:reads['rock_analysis'] = [ordered]@{ ok = $true; data = @(Read-Rocks $script:reads['list_nearby']) }
        $script:rockAt = Get-Date; $script:rockPos = $pos; $script:rockDue = $false
    }
    # docked to another ship or a structure: what its dock offers and its hold (read-only)
    Read-Dock
    # each cargo stack's own properties: only for stacks not read before
    $stacks = @()
    if ($script:reads['list_cargo'].ok) { $stacks = @($script:reads['list_cargo'].data[0].items) | Select-Object -First 120 }
    foreach ($it in $stacks) {
        $k = [string]$it.item_id
        if ($k -and -not $script:info.ContainsKey($k)) { $r1 = Read-One $PerItem @{ item_id = $it.item_id }; if ($r1.ok) { $script:info[$k] = $r1.data }; Start-Sleep -Milliseconds 120 }
    }
    $dstacks = @(); try { $dstacks = @(Find-Stacks $script:reads['list_dock_hold'].data) | Select-Object -First 80 } catch {}
    foreach ($it in $dstacks) { $k = [string]$it.item_id; if ($k -and -not $script:info.ContainsKey($k)) { $r1 = Read-One $PerItem @{ item_id = $it.item_id }; if ($r1.ok) { $script:info[$k] = $r1.data }; Start-Sleep -Milliseconds 120 } }
    $keep = [ordered]@{}; foreach ($it in @($stacks) + @($dstacks)) { $k = [string]$it.item_id; if ($k -and $script:info.ContainsKey($k)) { $keep[$k] = $script:info[$k] } }
    $script:reads['show_info_cargo'] = [ordered]@{ ok = $true; data = @($keep) }
    $script:cargoKey = ((@($stacks) + @($dstacks) | ForEach-Object { "$($_.item_id):$($_.quantity)" }) -join ',') + $(if ($script:dockKey) { '|docked:' + $script:dockKey.Split('|')[-1] } else { '' })
    $script:sysKey = $sysNow
    Publish
    $ship = ''; try { $ship = $script:reads['get_ship_state'].data[0].ship_name } catch {}
    $nr = @($script:reads['rock_analysis'].data).Count
    Say ("Read: {0} in {1}, {2} cargo stack(s){3}" -f $ship, $sysNow, @($stacks).Count, $(if ($nr) { ", $nr asteroid(s) near you" } else { '' })) 'Green'
}

# ---- exploring: visit each asteroid site in this system, read it, move on
# Runs a step at a time from the main loop, so the browser and the game events keep being served.
$script:pl = [ordered]@{ mode = 'explore'; route = @(); hops = @(); dest = $null; state = 'off'; msg = ''; sys = ''; done = @(); skipped = @(); target = $null; i = 0; total = 0; started = ''; log = (New-Object System.Collections.ArrayList); stopNear = 50000 }
$script:plNext = Get-Date; $script:plArrived = $false; $script:plParam = $null; $script:plVit = $null
function Pilot-Log($t, $c = 'Cyan') { Say "$(switch ($script:pl.mode) { 'travel' { 'Travel' } 'mine' { 'Mining' } 'deliver' { 'Courier' } 'go' { 'Panel' } default { 'Explore' } }): $t" $c; try { Add-Content -LiteralPath (Join-Path $dl 'efp_pilot_log.txt') -Value ("$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) $t") -Encoding UTF8 } catch {}; [void]$script:pl.log.Add([ordered]@{ at = (Get-Date).ToString('HH:mm:ss'); t = $t }); while ($script:pl.log.Count -gt 30) { $script:pl.log.RemoveAt(0) } }
function Pilot-Public {
    $t = $null; if ($script:pl.target) { $t = [ordered]@{ name = $script:pl.target.name; item_id = [string]$script:pl.target.item_id; distance = $script:pl.target.distance } }
    $dv = $null; if ($script:dv) { $dv = [ordered]@{ run = $script:dv.i + 1; runs = @($script:dv.runs).Count; leg = $script:dv.leg; moved = @($script:dv.moved); waiting = [bool]$script:dv.wait; progress = [string]$script:dv.progress } }
    $mn = $null; if ($script:mn) { $mn = [ordered]@{ loop = $script:mn.loop; loops = $script:mn.loops; leg = $script:mn.leg; rock = $script:mn.rockName; fill = $script:mn.fill; mined = $script:mn.total } }
    return [ordered]@{ mine = $mn; deliver = $dv; mode = $script:pl.mode; route = @($script:pl.route); hops = @($script:pl.hops); dest = $script:pl.dest; state = $script:pl.state; msg = $script:pl.msg; sys = $script:pl.sys; done = @($script:pl.done); skipped = @($script:pl.skipped); target = $t; total = $script:pl.total; started = $script:pl.started; log = @($script:pl.log); stopNear = $script:pl.stopNear }
}
function Pilot-Set($state, $msg) { $script:pl.state = $state; $script:pl.msg = $msg; if ($msg) { Pilot-Log $msg } ; Publish }
function Pilot-Conn { if ($script:pl.mode -in @('deliver', 'go')) { return $script:cc } elseif ($script:pl.mode -eq 'mine') { return $script:mc } else { return $script:pc } }
function Pilot-Cmd($name, $params) {
    $allow = if ($script:pl.mode -in @('deliver', 'go')) { $CourierCmds } elseif ($script:pl.mode -eq 'mine') { $MinerCmds } else { $PilotCmds }
    if ($allow -notcontains $name) { throw "refusing $name" }   # hard stop: casting, stop, the last km to a gate and a stargate jump only
    $c = Pilot-Conn; if (-not $c.proc -or $c.proc.HasExited) { Conn-Start $c }
    return Conn-Tool $c 'call_command' @{ name = $name; params = $params }
}
# is the pilot program paired (with nav) for this character?
# a connection opened before you clicked Allow keeps the old permissions, so pass -Fresh to reconnect
$script:plWhy = ''
function Pilot-Ready([switch]$Fresh) {
    try {
        $c = Pilot-Conn; $pn = $c.prog
        if ($Fresh) { Conn-Stop $c }
        if (-not $c.proc -or $c.proc.HasExited) { Conn-Start $c }
        $r = Conn-Tool $c 'call_command' @{ name = 'available_commands'; params = @{} }
        if (-not $r.ok) { $script:plWhy = "the game didn't answer for '$pn' (not paired yet?)"; Conn-Stop $c; return $false }
        $cmds = @($r.data | ForEach-Object { $_.commands })
        $w = @($cmds | Where-Object { $_.name -eq 'cast_plot' }); $ab = @($cmds | Where-Object { $_.name -eq 'cast_abort' })
        $ok = { param($c) $c.Count -gt 0 -and ($c[0].available -or ($c[0].reason -and $c[0].reason -ne 'scope_denied')) }   # paired, even if not possible this second
        if ($script:pl.mode -eq 'go' -and $script:go) { $gn = if ($script:go.kind -eq 'loot') { 'loot' } else { 'dock' }; $gk = @($cmds | Where-Object { $_.name -eq $gn })
            if (-not (& $ok $gk)) { $script:plWhy = "$gn not allowed for '$pn' yet"; return $false }; $script:plWhy = ''; return $true }
        if ($script:pl.mode -eq 'deliver') { $tk = @($cmds | Where-Object { $_.name -eq 'take_from_dock' })
            if (-not (& $ok $tk)) { $script:plWhy = "moving cargo not allowed for '$pn' yet"; return $false } }
        if ($script:pl.mode -eq 'mine') { $sm = @($cmds | Where-Object { $_.name -eq 'start_mining' })
            if (-not (& $ok $sm)) { $script:plWhy = "mining or unloading not allowed for '$pn' yet"; return $false } }
        if ((& $ok $w) -and (& $ok $ab)) { $script:plWhy = ''; return $true }
        $script:plWhy = if (-not (& $ok $w)) { "casting not allowed for '$pn' yet" } else { "'$pn' needs pairing again (now with 'ship', to cancel a cast)" }
        return $false
    } catch { $script:plWhy = "$_"; Conn-Stop (Pilot-Conn); return $false }
}
function Near-Objects { $n = Read-One 'list_nearby' @{ distance = 1e13 }; if ($n.ok) { $script:reads['list_nearby'] = $n; return @($n.data[0].objects) }; return @() }
# the sites: asteroid fields ("Wreck, Ruin & Debris") the game itself owns (owner 1: Stone Cluster, Grove, Shale...).
# Those owned by NPC factions (Okryda Domination Cluster, Reliquary Husk...) are skipped: they're defended.
# The game leaves 'name' empty for these; the site's name is its type_name.
function Is-Site($o) { return ($o.group_name -eq 'Wreck, Ruin & Debris' -and [string]$o.owner_id -eq '1') }
function Site-Name($o) { if ($o.name) { return [string]$o.name }; return [string]$o.type_name }
function Pick-Next($objs) {
    $seen = @($script:pl.done + $script:pl.skipped | ForEach-Object { $_.item_id })
    $sites = @($objs | Where-Object { (Is-Site $_) -and $seen -notcontains [string]$_.item_id })
    $script:pl.total = @($objs | Where-Object { Is-Site $_ }).Count
    return ($sites | Sort-Object { [double]$_.distance } | Select-Object -First 1)
}
# stop on our own: another ship close by, or our ship losing shield/armor/hull
function Vitals-Sum { $v = Read-One 'get_vitals' @{}; if (-not $v.ok) { return $null }; $s = 0.0; $n = 0
    foreach ($p in ($v.data[0].PSObject.Properties)) { if ($p.Name -match 'shield|armou?r|hull|structure' -and $p.Value -is [ValueType]) { $s += [double]$p.Value; $n++ } }
    if ($n) { return $s } else { return $null } }
# a ship nearby stops travel within 5 km (exploring: the range the website set), unless "Keep going when a ship is near" is ticked
function Pilot-Danger($objs, [switch]$NoShips, $Near = 0) {
    $lim = $(if ($Near -gt 0) { [double]$Near } else { [double]$script:pl.stopNear })
    try { if ($script:panel.Tag.sIgn.Checked) { $NoShips = $true } } catch {}
    $sh = @(); if (-not $NoShips) { $sh = @($objs | Where-Object { $_.category_name -eq 'Ship' -and [double]$_.distance -gt 500 -and [double]$_.distance -lt $lim -and $_.owner_name -ne $script:char -and -not ($script:myBalls -and $script:myBalls.ContainsKey([string]$_.ball_id)) }) }
    if ($sh.Count) { return "another ship is $([math]::Round([double]$sh[0].distance/1000)) km away ($($sh[0].owner_name))" }
    $v = Vitals-Sum; if ($null -ne $v -and $null -ne $script:plVit -and $v -lt $script:plVit * 0.97) { return 'your ship is taking damage' }
    if ($null -ne $v -and ($null -eq $script:plVit -or $v -gt $script:plVit)) { $script:plVit = $v }
    return $null
}
function Pilot-Halt($why) { $script:pl.fleeing = $false; $script:plHand = $null; $script:plLaid = $null; $script:plLaidTry = $false; try { if ($script:pl.mode -eq 'mine' -and $script:mn) { Mine-Beams-Off } } catch {}; Direct-Done; try { if ($script:pc.proc) { Pilot-Cmd 'cast_abort' @{} | Out-Null; Pilot-Cmd 'stop' @{} | Out-Null } } catch {}; Pilot-Set 'stopped' "Stopped: $why" }
# why a command was refused, in the game's words
function Cmd-Why($r) { $reason = ''; $msg = ''
    try { $e = $r.error; if ($e) { $reason = [string]$e.data.detail.reason; if (-not $reason) { $reason = [string]$e.data.code }; $msg = [string]$e.message } } catch {}
    if (-not $msg) { try { $d = @($r.data)[0]; $msg = [string]$d.message; if (-not $reason) { $reason = [string]$d.data.code; if ($d.data.detail.reason) { $reason = [string]$d.data.detail.reason } } } catch {} }
    if (-not $msg) { $msg = ($r | ConvertTo-Json -Depth 6 -Compress) }
    return ("$reason $msg").Trim() }
function Cast-Status { $s = Read-One 'get_cast_status' @{}; if ($s.ok) { return @($s.data)[0] }; return $null }
function Cast-Targets { $all = @(); $off = 0
    for ($i = 0; $i -lt 6; $i++) { $r = Read-One 'list_cast_targets' @{ offset = $off }; if (-not $r.ok) { break }; $d = @($r.data)[0]; $all += @($d.targets); if (@($d.targets).Count -lt 60) { break }; $off += 60 }
    return $all }
function Pilot-Skip($why) {
    try { Pilot-Cmd 'cast_abort' @{} | Out-Null } catch {}
    $t = $script:pl.target; $script:pl.skipped += [ordered]@{ name = $t.name; item_id = [string]$t.item_id; why = $why }
    Pilot-Log "Skipped $($t.name): $why" 'Yellow'; $script:pl.target = $null; $script:plTry = 0; $script:pl.state = 'next'; $script:plNext = (Get-Date).AddSeconds(3); Publish }
function Pilot-Start($body) {
    if ($script:pl.state -in $Busy) { return }
    $script:pl.mode = 'explore'; $script:pl.route = @(); $script:pl.hops = @(); $script:pl.dest = $null; $script:dv = $null; $script:mn = $null
    $sysNow = ''; try { $sysNow = [string]$script:reads['get_map_info'].data[0].title } catch {}
    $script:pl.sys = $sysNow; $script:pl.done = @(); $script:pl.skipped = @(); $script:pl.target = $null; $script:pl.started = (Get-Date).ToString('HH:mm:ss'); $script:plVit = $null; $script:plTry = 0; $script:plRetry = @(); $script:plRetried = @(); $script:plBlock = @{}
    if ($body -and $body.stopNear) { $script:pl.stopNear = [double]$body.stopNear * 1000 }
    if (Pilot-Ready -Fresh) { Pilot-Set 'next' "Exploring $sysNow" }
    else {
        Pilot-Log "Pairing '$PilotProgram' with $($script:char) (observe + nav + ship: casting, stop, gate jumps)" 'Yellow'
        Conn-Stop $script:pc
        try { $script:plPair = Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$PilotProgram`"", '--scopes', $PilotScopes) -WindowStyle Hidden -PassThru } catch { $script:plPair = $null }
        $script:plPairUntil = (Get-Date).AddMinutes(3)
        Pilot-Set 'pairing' "In the game, a window asks to allow '$PilotProgram' (observe, nav, ship): click Allow"
    }
    $script:plNext = Get-Date
}
# ---- Travel: along the route set on the map, through the stargates the map knows, casting to each gate
function Sys-Now { $m = Read-One 'get_map_info' @{}; if ($m.ok) { $script:reads['get_map_info'] = $m; try { return [string]$m.data[0].title } catch {} }; return '' }
function Sys-N($s) { return ([string]$s).ToLower() -replace '[^a-z0-9]', '' }
function Travel-Start($body) {
    $script:lastTravel = $body
    if ($script:pl.state -in $Busy) { return }
    $script:dv = $null; $script:mn = $null; $script:pl.mode = 'travel'; $script:pl.route = @($body.route | ForEach-Object { [string]$_ } | Where-Object { $_ }); $script:pl.hops = @(); $script:pl.dest = $null; $script:pl.direct = $null
    $script:pl.fleeing = [bool]$body.flee
    if ($body.direct -and $body.direct.name) { $script:pl.direct = [ordered]@{ name = [string]$body.direct.name; id = [string]$body.direct.id; casts = 0; best = $null; stuck = 0; wp = $false; miss = 0; waits = 0; wait = $false } }
    if ($body.dest -and $body.dest.target_id) { $script:pl.dest = [ordered]@{ target_id = [string]$body.dest.target_id; name = [string]$body.dest.name; sys = [string]$body.dest.sys } }
    elseif ($body.dest -and @($body.dest.m).Count -eq 3) { $script:pl.dest = [ordered]@{ m = @($body.dest.m | ForEach-Object { [double]$_ }); name = [string]$body.dest.name; sys = [string]$body.dest.sys } }
    $script:pl.sys = Sys-Now; $script:pl.done = @(); $script:pl.skipped = @(); $script:pl.target = $null; $script:pl.total = 0; $script:pl.started = (Get-Date).ToString('HH:mm:ss'); $script:plVit = $null; $script:plTry = 0
    if ($body.stopNear) { $script:pl.stopNear = [double]$body.stopNear * 1000 }
    if (-not @($script:pl.route).Count -and -not $script:pl.dest -and -not $script:pl.direct) { Pilot-Set 'error' 'Nothing to travel to'; return }
    $where = if ($script:pl.direct) { "$($script:pl.direct.name), casting in a straight line" } elseif (@($script:pl.route).Count) { "$(@($script:pl.route).Count) jump(s) to $(@($script:pl.route)[-1])" } else { $script:pl.dest.name }
    if (Pilot-Ready -Fresh) { Pilot-Set 'travel' "Travelling: $where" } else { Pair-Pilot }
    $script:plNext = Get-Date
}
function Pair-Pilot {
    $md = $script:pl.mode; $pn = if ($md -in @('deliver', 'go')) { $CourierProgram } elseif ($md -eq 'mine') { $MinerProgram } else { $PilotProgram }; $sc = if ($md -in @('deliver', 'go')) { $CourierScopes } elseif ($md -eq 'mine') { $MinerScopes } else { $PilotScopes }
    Pilot-Log "Pairing '$pn' with $($script:char) ($($sc -replace ',', ', '))" 'Yellow'
    Conn-Stop (Pilot-Conn)
    try { $script:plPair = Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$pn`"", '--scopes', $sc) -WindowStyle Hidden -PassThru } catch { $script:plPair = $null }
    $script:plPairUntil = (Get-Date).AddMinutes(3)
    Pilot-Set 'pairing' "In the game, a window asks to allow '$pn' ($($sc -replace ',', ', ')): click Allow"
}
# a cast to one target (a stargate or your waypoint); the 'tr-cast' state follows it to the end
function Travel-Cast($tid, $name, $now, $pt = $null, [switch]$Direct) {
    $script:castFrom = Ship-Pos
    $cp = if ($pt) { $pt } else { @{ target_id = [string]$tid } }
    $q = Read-One 'get_cast_quote' $cp
    if ($q.ok) { $qd = @($q.data)[0]
        $wait = 0; foreach ($w in @($qd.settle_left_s, $qd.cooldown_s)) { if ($w -ne $null -and [double]$w -gt $wait) { $wait = [double]$w } }
        if (-not $qd.castable -and $Direct -and ($qd.walled -eq $true -or [string]$qd.why_not -match 'generator power')) { Hand-Cast $tid $name $now $qd; return }
        if (-not $qd.castable) {
            if ($wait -gt 0 -and $wait -le 240) { Pilot-Log "Waiting $([math]::Ceiling($wait)) s before casting to $name (Emitters settling / cooling)" 'DarkGray'; $script:plNext = $now.AddSeconds([math]::Ceiling($wait) + 1); Publish; return }
            $why = [string]$qd.why_not; if (-not $why) { $why = 'the game says it can''t cast there now' }
            Pilot-Halt "can't cast to ${name}: $why"; return }
        $arrP = $null; try { if ($null -ne $qd.arrival -and $qd.arrival -is [ValueType]) { $arrP = [double]$qd.arrival } } catch {}
        if ($Direct -and $null -ne $arrP -and $arrP -lt 1) { Pilot-Log "This cast reaches only part of the way$(if ($arrP -le 0) { '' } else { " ($([math]::Round((1 - $arrP) * 100))% chance it comes down short)" }): it goes as far as it can toward $name" 'DarkGray' }
        elseif ($null -ne $arrP -and $arrP -le 0) { Pilot-Halt "something big (a sun, a planet...) is in the line of sight to $name from here: cast a little way aside yourself, then press Go again"; return }
    }
    $st0 = Cast-Status; $script:plArr0 = ''; $script:plPh0 = ''; try { $script:plArr0 = ($st0.arrival | ConvertTo-Json -Depth 6 -Compress); $script:plPh0 = ($st0.phase | ConvertTo-Json -Depth 4 -Compress) } catch {}
    $r = Pilot-Cmd 'cast_plot' $cp
    if (-not $r.ok) { $why = Cmd-Why $r
        if ($why -match 'held_still|system_loading|not_in_space' -and $script:plTry -lt 3) { $script:plTry++; Pilot-Log "Can't plot to $name yet ($why): trying again in 10 s" 'Yellow'; $script:plNext = $now.AddSeconds(10); return }
        if ($why -match 'NoCastingVector') { Pilot-Halt 'no Cast Vector Controller with Emitters online'; return }
        Pilot-Halt "can't cast to ${name}: $why"; return }
    $script:pl.target = [pscustomobject]@{ name = $name; item_id = [string]$tid; distance = $null }
    $script:plPhase = 'align'; $script:plT0 = $now; $script:plT1 = $now
    Pilot-Set 'tr-cast' "Casting to $name"; $script:plNext = $now.AddSeconds(2)
}
# ---- Deliveries: hub -> factory -> hub, run after run, along the routes and pick lists the planner sent
$script:dv = $null
function Sys-Same($a, $b) { return (Sys-N $a) -eq (Sys-N $b) }
function Deliver-Start($body) {
    if ($script:pl.state -in $Busy) { return }
    $b = $body; $hub = $b.hub; $fac = $b.fac
    if (-not $hub -or -not $fac -or -not $hub.ball -or -not $fac.ball -or @($hub.m).Count -ne 3 -or @($fac.m).Count -ne 3) { $script:pl.mode = 'deliver'; Pilot-Set 'error' 'The hub and the factory must both be saved (📍 on each) first'; return }
    $runs = @(); foreach ($r in @($b.runs)) { $one = @(); foreach ($x in @($r)) { $t = [string]@($x)[0]; $q = [double]@($x)[1]; if ($t -match '^\d+$' -and $q -gt 0) { $one += , @($t, $q) } }; if ($one.Count) { $runs += , $one } }
    if (-not $runs.Count) { $script:pl.mode = 'deliver'; Pilot-Set 'error' 'No pick list to deliver'; return }
    $bs = { param($x) [ordered]@{ sys = [string]$x.sys; m = @($x.m | ForEach-Object { [double]$_ }); ball = [string]$x.ball; name = [string]$x.name } }
    $script:dv = [ordered]@{ hub = (& $bs $hub); fac = (& $bs $fac); runs = $runs; i = 0; leg = 'to-hub'; ship = [string]$b.ship; toHub = @($b.toHub | ForEach-Object { [string]$_ }); there = @($b.there | ForEach-Object { [string]$_ }); back = @($b.back | ForEach-Object { [string]$_ }); moved = @(); q = @() }
    $script:pl.mode = 'deliver'; $script:pl.done = @(); $script:pl.skipped = @(); $script:pl.hops = @(); $script:pl.target = $null; $script:pl.started = (Get-Date).ToString('HH:mm:ss'); $script:plVit = $null; $script:plTry = 0
    if ($b.stopNear) { $script:pl.stopNear = [double]$b.stopNear * 1000 }
    $sh = Read-One 'get_ship_state' @{}; $sid = ''; try { $sid = [string]$sh.data[0].ship_item_id } catch {}
    if ($script:dv.ship -and $sid -ne $script:dv.ship) { Pilot-Set 'error' 'You are not in your courier ship: get into it, then press Start again'; return }
    if (Pilot-Ready -Fresh) { Deliver-Leg (Get-Date) } else { Pair-Pilot }
    $script:plNext = Get-Date
}
# set off on the current leg: to the hub (to load) or to the factory (to unload)
function Deliver-Leg($now) {
    $d = $script:dv; $cur = Sys-Now
    $toFac = $d.leg -eq 'to-fac'; $base = if ($toFac) { $d.fac } else { $d.hub }
    $route = if ($toFac) { $d.there } elseif ($d.i -eq 0 -and $d.leg -eq 'to-hub') { $d.toHub } else { $d.back }
    if (Sys-Same $cur $base.sys) { $route = @() }
    $script:pl.route = @($route); $script:pl.dest = [ordered]@{ m = $base.m; name = $base.name; sys = $base.sys }; $script:plTry = 0
    Pilot-Set 'travel' "Run $($d.i + 1) of $(@($d.runs).Count): $(if ($toFac) { "taking the load to $($base.name)" } else { "to $($base.name) to load" })"
    $script:plNext = $now
}
function Deliver-Arrived($now) { $script:dv.q = $null; $script:dv.wait = $false; $script:dv.cont = $false; $script:dv.near = $false; $script:dv.docked = $false; $script:dv.dockAsked = $false; $script:dv.closeAsked = $false; $script:dv.float = $false; $script:dv.undocking = $false; $script:plT0 = $now; Pilot-Set 'dl-xfer' "At $(if ($script:dv.leg -eq 'to-fac') { $script:dv.fac.name } else { $script:dv.hub.name }): getting alongside"; $script:plNext = $now }
# the only way a transfer is sent: the two saved bases, the run's item types, no more than the list
function Courier-Xfer($cmd, $ball, $p) {
    $d = $script:dv; $okBall = ($cmd -eq 'take_from_dock' -and [string]$ball -eq $d.hub.ball -and $d.docked -and $d.leg -ne 'to-fac')
    if ($XferCmds -notcontains $cmd -or -not $okBall) { throw "refusing $cmd at $ball" }
    $c = Pilot-Conn; if (-not $c.proc -or $c.proc.HasExited) { Conn-Start $c }
    $pp = @{}; foreach ($k in $p.Keys) { $pp[$k] = $p[$k] }
    $r = Conn-Tool $c 'call_command' @{ name = $cmd; params = $pp }
    try { Add-Content -LiteralPath (Join-Path $dl 'efp_pilot_log.txt') -Value ("$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) TRANSFER $cmd $($pp | ConvertTo-Json -Compress) -> $(if ($r.ok) { 'ok' } else { Cmd-Why $r })") -Encoding UTF8 } catch {}
    return $r
}
function Deliver-Xfer($now) {
    $d = $script:dv; $load = $d.leg -ne 'to-fac'; $base = if ($load) { $d.hub } else { $d.fac }; $run = @($d.runs)[$d.i]
    $objs = Near-Objects
    $dg = $null; if (-not ($script:pl.mode -eq 'mine' -and $script:mn -and $script:mn.flee)) { $dg = Pilot-Danger $objs -NoShips }; if ($dg) { Pilot-Halt $dg; return }   # at a base, parked ships are normal: only damage stops it here (not while fleeing to it)
    $st = @($objs | Where-Object { [string]$_.ball_id -eq $base.ball -or [string]$_.item_id -eq $base.ball }) | Select-Object -First 1
    if (-not $st) { Pilot-Halt "$($base.name) isn't in sight here"; return }
    if ($st.owner_name -and $st.owner_name -ne $script:char) { Pilot-Halt "$($base.name) belongs to $($st.owner_name), not you: no transfers"; return }
    $sd = [double]$st.distance
    # finished here: undock (if docked), then on to the next leg
    if ($d.undocking) {
        $dk = $null; try { $dk = @((Read-One 'get_dock_status' @{}).data)[0] } catch {}
        if ($dk -and $dk.docked) { if (($now - $script:plT0).TotalSeconds -gt 60) { Pilot-Halt "didn't undock from $($base.name) in a minute" ; return }; $script:plNext = $now.AddSeconds(2); return }
        $d.undocking = $false; $d.docked = $false
        if ($script:pl.mode -eq 'mine') { Mine-Unloaded $now; return }
        if ($load) { $d.leg = 'to-fac'; Deliver-Leg $now; return }
        $d.i++
        if ($d.i -ge @($d.runs).Count) { Refresh; Pilot-Set 'done' "All $(@($d.runs).Count) run(s) delivered to $($d.fac.name)"; return }
        $d.leg = 'to-hub'; Deliver-Leg $now; return }
    if (-not $d.near) {
        if ($sd -gt 240) {
            if (($now - $script:plT0).TotalSeconds -gt 180) { Pilot-Halt "didn't get alongside $($base.name) in 3 minutes"; return }
            if (-not $d.flying) { $r = Pilot-Cmd 'fly_to' @{ ball_id = [string]$st.ball_id; distance = 120 }; if (-not $r.ok) { Pilot-Halt "couldn't fly to $($base.name): $(Cmd-Why $r)"; return }; $d.flying = $true }
            $script:pl.target = [pscustomobject]@{ name = $base.name; item_id = $base.ball; distance = $sd }; Publish; $script:plNext = $now.AddSeconds(2); return }
        $d.near = $true; $d.flying = $false; $script:plT0 = $now
    }
    # dock at it (the game's F): transfers are made docked
    if (-not $d.docked -and -not $d.float) {
        $dk = $null; try { $dk = @((Read-One 'get_dock_status' @{}).data)[0] } catch {}
        if ($dk -and $dk.docked) { $d.docked = $true; Pilot-Log "Docked at $($base.name)" 'DarkGray' }
        elseif (-not $d.dockAsked) {
            $r = Dock-At ([string]$st.ball_id) ([string]$base.name)
            if (-not $r.ok) { Pilot-Halt "couldn't dock at $($base.name): $($r.why)"; return }
            $d.dockAsked = $true; $script:plT0 = $now; Pilot-Set 'dl-xfer' "Docking at $($base.name)"; $script:plNext = $now.AddSeconds(3); return }
        else {
            $ap = ''; try { $ap = [string]$dk.approach.state } catch {}
            if ($ap -in @('blocked', 'cannot_move', 'timed_out', 'cancelled', 'failed')) { Pilot-Halt "docking at $($base.name) ended: $ap"; return }
            if (($now - $script:plT0).TotalSeconds -gt 120) { Pilot-Halt "didn't dock at $($base.name) in 2 minutes"; return }
            Publish; $script:plNext = $now.AddSeconds(2); return }
    }
    if ($script:pl.mode -eq 'mine' -and $script:mn -and $script:mn.flee -and ($d.docked -or $d.float)) { $w = $script:mn.fleeWhy; $script:mn = $null; $script:dv = $null; Refresh; Pilot-Set 'stopped' "Fled to $($base.name) and docked: mining stopped ($w)"; try { $script:panel.Flash() } catch {}; return }
    # what to move: built once per stop
    # dock and wait: the game lets a program take from a dock's Cargo Access hold (whole stacks) but not put anything into an
    # assembly, so EFP takes what it can at the hub and otherwise waits for you to move the items; it carries on once the hold shows it
    $want = @{}; foreach ($x in $run) { $want[[string]$x[0]] = [double]$x[1] }
    if (-not $d.wait) {
        $d.base0 = (Cargo-Now).by; $d.wait = $true; $d.cont = $false; $script:plT0 = $now; $d.carried = @{}
        if ($load) {
            # whole stacks of the run's item types from the hub's Cargo Access hold, never more than the list says
            if ($d.docked) { $lh = Read-One 'list_dock_hold' @{}; $stk = @(); try { $stk = @(Find-Stacks $lh.data) } catch {}
                foreach ($t in $want.Keys) { $left = $want[$t]
                    foreach ($s in @($stk | Where-Object { [string]$_.type_id -eq $t } | Sort-Object { [double]$_.quantity })) {
                        if ([double]$s.quantity -gt $left + 1e-6) { continue }
                        $r = Courier-Xfer 'take_from_dock' $st.ball_id @{ item_id = [string]$s.item_id }
                        if ($r.ok) { $left -= [double]$s.quantity; Pilot-Log "Took $($s.quantity) of type $t from $($base.name)'s Cargo Access hold" 'DarkGray' } else { Pilot-Log "Couldn't take from the dock hold: $(Cmd-Why $r)" 'Yellow'; break } } } }
            Pilot-Set 'dl-xfer' "Docked at $($base.name): load run $($d.i + 1)'s pick list into your hold (the list is on the planner). EFP carries on once it's aboard"
        } else {
            foreach ($m in @($d.moved | Where-Object { $_.run -eq $d.i -and $_.cmd -eq 'take_from_storage' })) { $d.carried[$m.t] = [double]$d.carried[$m.t] + [double]$m.q }
            if ($script:pl.mode -eq 'mine' -and $d.docked) { if (Miner-Store $st $d) { $script:plNext = $now.AddSeconds(2); return } }
            Pilot-Set 'dl-xfer' "Docked at $($base.name): move the load from your hold into $($base.name). EFP carries on once it has left the hold"
        }
        $script:plNext = $now.AddSeconds(3); return
    }
    $cg = (Cargo-Now).by; $done = $true; $have = 0; $tot = 0
    if ($load) {
        foreach ($t in $want.Keys) { $tot++; $got = [double]$cg[$t] - [double]$d.base0[$t]; if ($got -ge $want[$t] * 0.999) { $have++ } else { $done = $false } }
    } else {
        foreach ($t in $d.carried.Keys) { $tot++; $left = [double]$cg[$t] - ([double]$d.base0[$t] - [double]$d.carried[$t]); if ($left -le [math]::Max(0.001, $d.carried[$t] * 0.001)) { $have++ } else { $done = $false } }
    }
    $d.progress = "$have of $tot"
    if (-not $done -and -not $d.cont) { Publish; $script:plNext = $now.AddSeconds(4); return }
    if ($load) { foreach ($t in $want.Keys) { $got = [double]$cg[$t] - [double]$d.base0[$t]; if ($got -gt 0) { $d.moved += [ordered]@{ run = $d.i; cmd = 'take_from_storage'; t = $t; q = [math]::Min($got, $want[$t]); at = (Get-Date).ToString('HH:mm:ss') } } } }
    Pilot-Log "$(if ($load) { 'Loaded' } else { 'Unloaded' }) at $($base.name)$(if ($d.cont -and -not $done) { ' (you pressed Continue)' })" 'DarkGray'
    $d.wait = $false
    # this stop is done: undock, then the next leg
    $d.closer = $false
    if ($d.docked) { $r = Pilot-Cmd 'undock' @{}; if (-not $r.ok) { Pilot-Halt "couldn't undock from $($base.name): $(Cmd-Why $r)"; return } }
    $d.undocking = $true; $script:plT0 = $now; Pilot-Set 'dl-xfer' "$(if ($load) { 'Loaded' } else { 'Unloaded' }) at $($base.name)$(if ($d.docked) { ': undocking' })"; $script:plNext = $now.AddSeconds(4)
}
# ---- Mining: site -> rock -> hold full -> hub (dock, unload what was mined) -> back, loop after loop
$script:mn = $null
function Cargo-Now { $lc = Read-One 'list_cargo' @{}; $its = @(); $cap = 0.0; $used = 0.0
    try { $d0 = @($lc.data)[0]; $its = @($d0.items); foreach ($c in @($d0.containers | Where-Object { -not $_.dedicated })) { $cap += [double]$c.capacity; $used += [double]$c.used } } catch {}
    $by = @{}; foreach ($i in $its) { $t = [string]$i.type_id; $by[$t] = [double]$by[$t] + [double]$i.quantity }
    return [ordered]@{ by = $by; cap = $cap; used = $used; fill = $(if ($cap -gt 0) { $used / $cap } else { 0 }) } }
# the miner's only way to put anything anywhere: the hub it was given, the ore types this trip mined, no more than was mined.
# A Smart Storage Unit is on chain, so your wallet signs each move (the reason the Miner asks for 'wallet').
function Miner-Store($st, $d) {
    if ([string]$st.ball_id -ne [string]$script:mn.hub.ball -and [string]$st.item_id -ne [string]$script:mn.hub.ball) { return $false }
    $lc = Read-One 'list_cargo' @{}; $its = @(); try { $its = @(@($lc.data)[0].items) } catch {}
    $c = Pilot-Conn; if (-not $c.proc -or $c.proc.HasExited) { Conn-Start $c }
    $moved = 0; $fail = ''
    foreach ($t in @($d.carried.Keys)) { $left = [double]$d.carried[$t]
        foreach ($i in @($its | Where-Object { [string]$_.type_id -eq $t -and -not $_.is_fuel } | Sort-Object { [double]$_.quantity })) {
            if ($left -le 0.0001) { break }
            $q = [math]::Min([double]$i.quantity, $left); $pp = @{ ball_id = [string]$st.ball_id; item_id = [string]$i.item_id }; if ($q -lt [double]$i.quantity - 0.0001) { $pp.quantity = $q }
            $r = Conn-Tool $c 'call_command' @{ name = 'put_in_storage'; params = $pp }
            try { Add-Content -LiteralPath (Join-Path $dl 'efp_pilot_log.txt') -Value ("$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) STORE put_in_storage $($pp | ConvertTo-Json -Compress) -> $(if ($r.ok) { 'ok' } else { Cmd-Why $r })") -Encoding UTF8 } catch {}
            if ($r.ok) { $left -= $q; $moved++ } else { $fail = Cmd-Why $r; break } }
        if ($fail) { break } }
    if ($fail -match 'scope_denied|wallet') {
        Pilot-Log "The Miner isn't allowed to sign storage moves yet: in the game, allow '$MinerProgram' again (it now asks for wallet too). This time, move the ore yourself" 'Yellow'
        try { Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$MinerProgram`"", '--scopes', $MinerScopes) -WindowStyle Hidden | Out-Null } catch {}
        return $false }
    if ($fail) { Pilot-Log "Putting the ore into $($script:mn.hub.name) was refused ($fail): move it yourself this time" 'Yellow'; return $false }
    Pilot-Log "Put $moved stack(s) of ore into $($script:mn.hub.name)" 'Green'; return $true
}
# 'Flee if attacked': cast straight to the hub, dock, and stop
function Mine-FleeIf($why, $now) {
    $m = $script:mn; if ($script:pl.mode -ne 'mine' -or -not $m -or -not $m.fleeOpt -or $m.flee) { return $false }
    try { Mine-Beams-Off } catch {}; try { Pilot-Cmd 'cast_abort' @{} | Out-Null } catch {}
    $m.flee = $true; $m.fleeWhy = $why
    if ($m.fleeTo -eq 'space') {
        $pt = Flee-Point
        if (-not $pt) { Pilot-Log 'No clear line 3 light seconds out: fleeing to the hub instead' 'Yellow' }
        else {
            $script:dv = $null; $script:pl.route = @(); $script:pl.dest = [ordered]@{ m = $pt; name = 'open space 3 light seconds away'; sys = (Sys-Now) }; $script:plTry = 0; $m.leg = 'flee'
            Pilot-Set 'travel' "FLEEING 3 light seconds out: $why"; try { $script:panel.Flash(); [System.Media.SystemSounds]::Exclamation.Play() } catch {}
            $script:plNext = $now; return $true } }
    $script:dv = [ordered]@{ hub = $m.hub; fac = $m.hub; runs = @(, @()); i = 0; leg = 'to-fac'; moved = @(); q = $null }
    $script:pl.route = @(); $script:pl.dest = [ordered]@{ m = $m.hub.m; name = $m.hub.name; sys = $m.hub.sys }; $script:plTry = 0; $m.leg = 'to-hub'
    Pilot-Set 'travel' "FLEEING to $($m.hub.name): $why"; try { $script:panel.Flash(); [System.Media.SystemSounds]::Exclamation.Play() } catch {}
    $script:plNext = $now; return $true
}
# a point 3 light seconds out with a clear line: away from the nearest other ship first, then other ways round;
# each is checked with the game's own cast quote (a sun, planet or anything big in the line makes the cast break)
function Flee-Point {
    $ss = Read-One 'get_ship_state' @{}; $pos = $null; try { $pos = @($ss.data[0].position | ForEach-Object { [double]$_ }) } catch {}
    if (-not $pos -or $pos.Count -ne 3) { Pilot-Log "FLEE: couldn't read where your ship is ($(Cmd-Why $ss))" 'Yellow'; return $null }
    $fleeDist = 3 * 299792458.0; $dirs = @(); $best = $null; $bestA = 0.0; $firstWhy = ''
    try { $sh = @((Near-Objects) | Where-Object { $_ -and $_.category_name -eq 'Ship' -and [string]$_.owner_name -ne [string]$script:char } | Sort-Object { [double]$_.distance }) | Select-Object -First 1
        if ($sh) { $g = Read-One 'get_direction' @{ ball_id = [string]$sh.ball_id }; $v = @(@($g.data)[0].direction | ForEach-Object { - [double]$_ }); if ($v.Count -eq 3) { $dirs += , $v } } } catch {}
    $r2 = [math]::Sqrt(0.5); $dirs += @(@(0, 1, 0), @(0, -1, 0), @(1, 0, 0), @(-1, 0, 0), @(0, 0, 1), @(0, 0, -1), @($r2, $r2, 0), @(-$r2, $r2, 0), @(0, $r2, $r2), @(0, $r2, -$r2))
    foreach ($d in $dirs) {
        $x = $pos[0] + $d[0] * $fleeDist; $y = $pos[1] + $d[1] * $fleeDist; $z = $pos[2] + $d[2] * $fleeDist
        $q = Read-One 'get_cast_quote' @{ target_id = 0; distance = [math]::Round($fleeDist); x = $x; y = $y; z = $z }
        if (-not $q.ok) { if (-not $firstWhy) { $firstWhy = Cmd-Why $q }; continue }; $qd = @($q.data)[0]
        $arr = 1.0; try { if ($null -ne $qd.arrival) { $arr = [double]$qd.arrival } } catch {}
        if (-not $qd.castable) { if (-not $firstWhy) { $firstWhy = "$($qd.why_not) $($qd.limit)".Trim() }; continue }
        if ($arr -ge 0.9) { Pilot-Log "FLEE: line clear, $([math]::Round($arr * 100))% chance it arrives unbroken" 'DarkGray'; return @($x, $y, $z) }
        if ($arr -gt $bestA) { $bestA = $arr; $best = @($x, $y, $z) }
    }
    if ($best) { Pilot-Log "FLEE: no fully clear line; taking the best one ($([math]::Round($bestA * 100))% chance it arrives unbroken)" 'Yellow'; return $best }
    Pilot-Log "FLEE: no line out could be cast$(if ($firstWhy) { " (the game says: $firstWhy)" })" 'Yellow'
    return $null
}
# the FLEE button: stop everything, cast 3 light seconds out into open space at once, on a line nothing blocks
function Flee-Now {
    $script:pl.mode = 'travel'; Pilot-Log 'FLEE pressed' 'Red'
    try { $script:panel.Tag.tabs.SelectedIndex = 0 } catch {}
    try { if ($script:mn) { Mine-Beams-Off } } catch {}
    if ($script:pl.state -in $Busy) { $script:mn = $null; $script:dv = $null; Pilot-Halt 'you pressed FLEE' }
    $script:mn = $null; $script:dv = $null; $script:pl.mode = 'travel'
    if (-not (Pilot-Ready -Fresh)) { Pilot-Set 'error' "FLEE: the pilot program isn't answering ($($script:plWhy)): press Pair all, click Allow, then FLEE again"; return }
    Pilot-Log 'FLEE: finding a clear line 3 light seconds out' 'Red'
    $pt = Flee-Point
    if (-not $pt) { Pilot-Set 'error' 'FLEE: no line out could be cast from here: cast away yourself'; return }
    $script:wantTravel = @{ route = @(); dest = @{ m = $pt; name = 'open space 3 light seconds away'; sys = (Sys-Now) }; flee = $true }
}
# start a run from the Mining tab: this spot (the waypoint marker at the rocks), a rock or the nearest, your hub here, trips
function Mine-FromPanel {
    $P = $script:panel.Tag
    if ($script:pl.state -in $Busy) { Say 'Something is already running: stop it first' 'Yellow'; return }
    if (-not $script:amHub) { Say 'Set the hub first: Find assemblies, pick yours, press Set hub' 'Yellow'; return }
    if (-not $script:amSpot) { Say 'Mark the mining spot first: fly to the rocks, press Mark this spot' 'Yellow'; return }
    if (-not (Sys-Same $script:amSpot.sys $script:amHub.sys)) { Say "The spot ($($script:amSpot.sys)) and the hub ($($script:amHub.sys)) must be in the same system" 'Yellow'; return }
    $rk = ''; $rn = ''; $i = $P.amRock.SelectedIndex; if ($i -gt 0 -and $i - 1 -lt @($script:amRocks).Count) { $o = @($script:amRocks)[$i - 1]; $rk = [string]$o.ball_id; $rn = $(if ($o.name) { [string]$o.name } else { [string]$o.type_name }) }
    $b = [pscustomobject]@{ site = [pscustomobject]@{ m = $script:amSpot.m; name = $script:amSpot.name; sys = $script:amSpot.sys }; rock = $rk; rockName = $rn
        hub = [pscustomobject]@{ sys = $script:amHub.sys; m = $script:amHub.m; ball = $script:amHub.ball; name = $script:amHub.name }; toSite = @(); back = @(); there = @()
        loops = [int]$P.amLoops.Value; full = 0.95; flee = [bool]$P.amFlee.Checked; fleeTo = $(if ($P.amFleeTo.SelectedIndex -eq 1) { 'space' } else { 'hub' }) }
    Say "Auto-mine: $([int]$P.amLoops.Value) trip(s) between $($script:amSpot.name) and $($script:amHub.name)$(if ($P.amFlee.Checked) { ', flee if attacked' })" 'Cyan'
    $script:wantMine = $b
}
function Mine-Start($body) {
    $script:lastMine = $body
    if ($script:pl.state -in $Busy) { return }
    $b = $body; $script:dv = $null
    if (-not $b.site -or (-not $b.site.target_id -and @($b.site.m).Count -ne 3 -and -not $b.site.gid) -or -not $b.hub -or -not $b.hub.ball -or @($b.hub.m).Count -ne 3) { $script:pl.mode = 'mine'; Pilot-Set 'error' 'Pick the site to mine and a pinned hub first'; return }
    $bs = { param($x) [ordered]@{ sys = [string]$x.sys; m = @($x.m | ForEach-Object { [double]$_ }); ball = [string]$x.ball; name = [string]$x.name } }
    $sm = $null; if (@($b.site.m).Count -eq 3) { $sm = @($b.site.m | ForEach-Object { [double]$_ }) }
    $script:mn = [ordered]@{ site = [ordered]@{ target_id = [string]$b.site.target_id; m = $sm; gid = [string]$b.site.gid; rift = [bool]$b.site.rift; name = [string]$b.site.name; sys = [string]$b.site.sys }; rock = [string]$b.rock; rockName = [string]$b.rockName
        hub = (& $bs $b.hub); toSite = @($b.toSite | ForEach-Object { [string]$_ }); back = @($b.back | ForEach-Object { [string]$_ }); there = @($b.there | ForEach-Object { [string]$_ })
        loops = [math]::Max(1, [int]$b.loops); loop = 1; leg = 'to-site'; fleeOpt = [bool]$b.flee; fleeTo = $(if ([string]$b.fleeTo -eq 'space') { 'space' } else { 'hub' }); flee = $false; fleeWhy = ''; full = $(if ($b.full) { [double]$b.full } else { 0.95 }); ores = @($b.ores | ForEach-Object { [string]$_ })
        tried = @(); before = $null; beams = @(); fill = 0; total = 0; seen = @(); miss = 0; aimTry = 0 }
    $script:pl.mode = 'mine'; $script:pl.done = @(); $script:pl.skipped = @(); $script:pl.hops = @(); $script:pl.target = $null; $script:pl.started = (Get-Date).ToString('HH:mm:ss'); $script:plVit = $null; $script:plTry = 0
    if ($b.stopNear) { $script:pl.stopNear = [double]$b.stopNear * 1000 }
    if (Pilot-Ready -Fresh) { Mine-Leg (Get-Date) } else { Pair-Pilot }
    $script:plNext = Get-Date
}
function Mine-Leg($now) {
    $m = $script:mn; $cur = Sys-Now
    if ($m.leg -eq 'to-site') {
        $route = if ($m.loop -eq 1) { $m.toSite } else { $m.there }; if (Sys-Same $cur $m.site.sys) { $route = @() }
        $script:pl.route = @($route); $script:plTry = 0
        $script:pl.dest = if ($m.site.m) { [ordered]@{ m = $m.site.m; name = $m.site.name; sys = $m.site.sys } } elseif ($m.site.target_id) { [ordered]@{ target_id = $m.site.target_id; name = $m.site.name; sys = $m.site.sys } } else { $null }
        if (-not $script:pl.dest) { if (@($route).Count) { Pilot-Halt 'the rift has no saved point: scan it again from its system'; return }; Mine-AtSite $now; return }
        Pilot-Set 'travel' "Trip $($m.loop) of $($m.loops): to $($m.site.name) to mine"
    } else {
        $route = $m.back; if (Sys-Same $cur $m.hub.sys) { $route = @() }
        $script:pl.route = @($route); $script:pl.dest = [ordered]@{ m = $m.hub.m; name = $m.hub.name; sys = $m.hub.sys }; $script:plTry = 0
        Pilot-Set 'travel' "Trip $($m.loop) of $($m.loops): hold full, taking the ore to $($m.hub.name)"
    }
    $script:plNext = $now
}
function Mine-AtSite($now) { $m = $script:mn; $m.before = Cargo-Now; $m.ball = $null; $m.beams = @(); $m.near = $false; $m.flying = $false; $m.miss = 0; $m.aimTry = 0; $m.resolving = $false; $script:plT0 = $now
    $m.seen = @((Near-Objects) | ForEach-Object { [string]$_.ball_id })   # what was here before mining: anything new nearby that is ore was dropped by us
    Pilot-Set 'mn-mine' "At $($m.site.name): finding the rock"; $script:plNext = $now }
function Mine-Beams-Off { foreach ($bm in @($script:mn.beams)) { try { Pilot-Cmd 'stop_mining' @{ module_id = [string]$bm } | Out-Null } catch {} }; $script:mn.beams = @() }
function Mine-Full($now, $why) {
    $m = $script:mn; Mine-Beams-Off
    $after = Cargo-Now; $gain = @(); foreach ($t in $after.by.Keys) { $g = [double]$after.by[$t] - [double]$m.before.by[$t]; if ($g -gt 0) { $gain += , @($t, $g) } }
    if (-not $gain.Count) { Pilot-Halt "$why, and nothing was mined on this trip"; return }
    $m.total += ($gain | ForEach-Object { $_[1] } | Measure-Object -Sum).Sum
    # unload through the courier's guarded transfer: the hub only, only what this trip mined
    $moved = @(); foreach ($x in $gain) { $moved += [ordered]@{ run = 0; cmd = 'take_from_storage'; t = $x[0]; q = $x[1]; at = (Get-Date).ToString('HH:mm:ss') } }
    $script:dv = [ordered]@{ hub = $m.hub; fac = $m.hub; runs = @(, $gain); i = 0; leg = 'to-fac'; moved = $moved; q = $null }
    Pilot-Log "${why}: $(@($gain).Count) kind(s) of ore mined" 'DarkGray'
    $m.leg = 'to-hub'; Mine-Leg $now }
function Mine-Unloaded($now) {
    $m = $script:mn; $script:dv = $null
    if ($m.loop -ge $m.loops) { Refresh; Pilot-Set 'done' "Mining done: $($m.loops) trip(s) unloaded at $($m.hub.name)"; return }
    $m.loop++; $m.leg = 'to-site'; Mine-Leg $now }
function Mine-Step($now) {
    $m = $script:mn; $objs = Near-Objects
    $dg = Pilot-Danger $objs; if ($dg) { if (Mine-FleeIf $dg $now) { return }; Pilot-Halt $dg; return }
    $cg = Cargo-Now; $m.fill = [math]::Round($cg.fill, 3)
    if ($cg.fill -ge $m.full) { Mine-Full $now 'Hold full'; return }
    # the rock: the one picked on the map, else the nearest untried asteroid
    $rk = $null; if ($m.ball) { $rk = @($objs | Where-Object { [string]$_.ball_id -eq $m.ball }) | Select-Object -First 1 }
    if (-not $rk) {
        if ($m.ball) { Pilot-Log "$($m.rockName) is gone (mined out?)" 'DarkGray'; $m.tried += $m.ball; Mine-Beams-Off; $m.ball = $null }
        if ($m.site.rift) {
            # the rift: the one picked (by its game id), else the nearest Crude Rift; one seen only as a signature shows once we are close
            if ($m.site.gid) { $rk = @($objs | Where-Object { [string]$_.item_id -eq $m.site.gid -and -not ($m.tried -contains [string]$_.ball_id) }) | Select-Object -First 1 }
            if (-not $rk) { $rk = @($objs | Where-Object { $_.group_name -eq 'Crude Rift' -and [double]$_.distance -lt 150000 -and -not ($m.tried -contains [string]$_.ball_id) } | Sort-Object { [double]$_.distance }) | Select-Object -First 1 }
            if (-not $rk -and $m.site.m -and -not $m.resolving) { $r = Pilot-Cmd 'fly_to' @{ ball_id = 0; x = $m.site.m[0]; y = $m.site.m[1]; z = $m.site.m[2] }; $m.resolving = $true; $script:plT0 = $now
                Pilot-Set 'mn-mine' "Flying to the rift's signature so it shows"; $script:plNext = $now.AddSeconds(3); return }
            if (-not $rk -and $m.resolving -and ($now - $script:plT0).TotalSeconds -lt 240) { Publish; $script:plNext = $now.AddSeconds(3); return }
        } else {
        if ($m.rock -and -not ($m.tried -contains $m.rock)) { $rk = @($objs | Where-Object { [string]$_.item_id -eq $m.rock }) | Select-Object -First 1 }
        if (-not $rk) { $rk = @($objs | Where-Object { $_.category_name -eq 'Asteroid' -and $_.group_name -eq 'Asteroid' -and [double]$_.distance -lt 150000 -and -not ($m.tried -contains [string]$_.ball_id) -and -not ($m.tried -contains [string]$_.item_id) } | Sort-Object { [double]$_.distance }) | Select-Object -First 1 } }
        if (-not $rk) { if ($cg.used -gt [double]$m.before.used) { Mine-Full $now $(if ($m.site.rift) { 'The rift is used up' } else { 'No rock left here' }); return }; Pilot-Halt "$(if ($m.site.rift) { 'no rift to mine' } else { 'no rock left to mine' }) at $($m.site.name)"; return }
        $m.ball = [string]$rk.ball_id; $m.rockName = $(if ($rk.name) { [string]$rk.name } else { [string]$rk.type_name }); $m.near = $false; $m.flying = $false; $script:plT0 = $now }
    $rd = [double]$rk.distance; $script:pl.target = [pscustomobject]@{ name = $m.rockName; item_id = [string]$rk.item_id; distance = $rd }
    if (-not $m.near) {
        if ($rd -gt 900) {
            if (($now - $script:plT0).TotalSeconds -gt 180) { Pilot-Halt "didn't reach $($m.rockName) in 3 minutes"; return }
            if (-not $m.flying) { $r = Pilot-Cmd 'fly_to' @{ ball_id = [string]$rk.ball_id; distance = 400 }; if (-not $r.ok) { Pilot-Halt "couldn't fly to $($m.rockName): $(Cmd-Why $r)"; return }; $m.flying = $true; Pilot-Set 'mn-mine' "Flying to $($m.rockName)" }
            Publish; $script:plNext = $now.AddSeconds(2); return }
        $m.near = $true; $m.flying = $false; try { Pilot-Cmd 'stop' @{} | Out-Null } catch {}
    }
    # the lasers: fitted, online, loaded extractors (Cutting Lasers for rock; the Crude Matter Extractor is for rifts)
    if (-not @($m.beams).Count) {
        $lm = Read-One 'list_modules' @{}; $mods = @(); try { $mods = @(@($lm.data)[0].modules) } catch {}
        $bx = @($mods | Where-Object { $_.group_name -eq 'Extractor' -and $_.online -and $_.charge -and (([string]$_.type_name) -match 'Crude') -eq [bool]$m.site.rift })
        if (-not $bx.Count) { Pilot-Halt $(if ($m.site.rift) { 'no Crude Matter Extractor online with a lens loaded' } else { 'no mining laser online with a lens loaded' }); return }
        foreach ($x in $bx) { $r = Pilot-Cmd 'start_mining' @{ module_id = [string]$x.module_id; ball_id = [string]$rk.ball_id }
            if ($r.ok) { $m.beams += [string]$x.module_id } else { $why = Cmd-Why $r; if ($why -match 'not_mineable') { $m.tried += $m.ball; $m.ball = $null; Pilot-Log "$($m.rockName) can't be mined: trying another" 'Yellow'; $script:plNext = $now.AddSeconds(1); return }; Pilot-Log "A laser didn't start: $why" 'Yellow' } }
        if (-not @($m.beams).Count) { Pilot-Halt "the lasers wouldn't start on $($m.rockName)"; return }
        Pilot-Set 'mn-mine' "Mining $($m.rockName) with $(@($m.beams).Count) laser(s)"; $script:plNext = $now.AddSeconds(4); return }
    # beams on: still cutting? (a face mined away leaves the beam hitting nothing: aim at another part)
    $hit = $false; $fails = @()
    foreach ($bm in @($m.beams)) { $bs = Read-One 'get_beam_state' @{ module_id = [string]$bm }; try { $bd = @($bs.data)[0]; if ($bd.hitting) { $hit = $true }; $fails += @($bd.failures | ForEach-Object { [string]$_.reason }) } catch {} }
    if ($fails -match 'NoCharges') { Pilot-Halt 'a mining lens is worn out (NoCharges): load a new one'; return }
    if ($fails -match 'MiningLaserTooWeak') { $m.tried += $m.ball; Mine-Beams-Off; $m.ball = $null; Pilot-Log "$($m.rockName) is too hard for these lasers: trying another" 'Yellow'; $script:plNext = $now.AddSeconds(2); return }
    if (-not $hit) { $m.miss++
        if ($m.miss -ge 3) { $m.miss = 0; $m.aimTry++
            if ($m.aimTry -gt 4) { $m.tried += $m.ball; Mine-Beams-Off; $m.ball = $null; Pilot-Log "Nothing left to cut on $($m.rockName): next rock" 'DarkGray'; $script:plNext = $now.AddSeconds(2); return }
            $o = @(@(30, 0, 0), @(0, 30, 0), @(0, 0, 30), @(-30, -30, 0))[$m.aimTry - 1]
            foreach ($bm in @($m.beams)) { try { Pilot-Cmd 'aim_mining' @{ module_id = [string]$bm; x = $o[0]; y = $o[1]; z = $o[2] } | Out-Null } catch {} } } }
    else { $m.miss = 0 }
    # ore that dropped beside the rock (loose regolith: category Asteroid, not a whole asteroid; new since we came, within reach): reel it in
    foreach ($p in @($objs | Where-Object { [double]$_.distance -lt 2500 -and -not ($m.seen -contains [string]$_.ball_id) -and $_.category_name -eq 'Asteroid' -and $_.group_name -ne 'Asteroid' } | Select-Object -First 3)) {
        $r = Pilot-Cmd 'take' @{ ball_id = [string]$p.ball_id }; $m.seen += [string]$p.ball_id
        if ($r.ok) { Pilot-Log "Reeled in $($p.type_name)" 'DarkGray' } }
    Publish; $script:plNext = $now.AddSeconds(4)
}
# a laid cast: Cast Torches from cargo are charged, laid round the ship and cast it (the Torch Ejector lays them; no spare-power wall)
function Torch-Cast($tid, $name, $now, $qd) {
    $need = ''; try { if ($qd -and $qd.wall_mw) { $need = " (it needs $([math]::Round([double]$qd.wall_mw)) MW spare, the ship has $([math]::Round([double]$qd.spare_mw)) MW)" } } catch {}
    if ($qd) { Pilot-Log "Your ship hasn't the spare power for a cast to another system${need}: trying a laid cast with Cast Torches from cargo" 'Yellow' } else { Pilot-Log "Lined up on ${name}: laying the Cast Torches" 'DarkGray' }
    $c = Pilot-Cmd 'charge_torches' @{}
    if (-not $c.ok) { Pilot-Halt "no laid cast either: charging the Torches was refused ($(Cmd-Why $c)). A cast to another system needs more spare generator power, or Torches and an online Torch Ejector"; return }
    $cd = @($c.data)[0]; $n = 0; try { $n = [int]$cd.deployable } catch {}
    if ($n -le 0) { Pilot-Halt "no laid cast: no Cast Torches in cargo are ready to lay (charge_torches found none deployable)"; return }
    # the fullest Torches go (the game would otherwise pick its own)
    $ids = @(@($cd.torches) | Where-Object { $_ -and [double]$_.capacity -gt 0 -and [double]$_.charge -ge 0.99 * [double]$_.capacity } | Sort-Object { - [double]$_.charge } | Select-Object -First ([math]::Min($n, 3)) | ForEach-Object { [string]$_.item_id })
    if ($ids.Count -lt $n) { $dx = $script:pl.direct; if ($dx) { $dx.waits++; $dx.wait = $true; $dx.casts-- }; if ($dx -and $dx.waits -gt 30) { Pilot-Halt "the Cast Torches didn't fill up in 2.5 minutes"; return }
        Pilot-Log "Charging the Cast Torches ($($ids.Count) of $n full)" 'DarkGray'; $script:pl.state = 'travel'; $script:plNext = $now.AddSeconds(5); Publish; return }
    $q = Read-One 'get_cast_quote' @{ target_id = [string]$tid; lanterns = $n }
    if ($q.ok) { $qd2 = @($q.data)[0]
        # charging the Torches drew the ship's Capacitors down: the cast itself needs them full again first
        $short = $false; try { $short = [double]$qd2.charge_held -lt [double]$qd2.charge_need } catch {}
        if ($short -or -not $qd2.castable) {
            $dx = $script:pl.direct
            if ($short -and $dx -and $dx.waits -le 30) { $dx.waits++; $dx.wait = $true; $dx.casts--; Pilot-Log "Waiting for the Capacitors to refill after charging the Torches ($([math]::Round([double]$qd2.charge_held)) of $([math]::Round([double]$qd2.charge_need)) MJ)" 'DarkGray'; $script:pl.state = 'travel'; $script:plNext = $now.AddSeconds(5); Publish; return }
            $why = [string]$qd2.why_not; if (-not $why) { $why = $(if ($short) { "the Capacitors hold $([math]::Round([double]$qd2.charge_held)) MJ of the $([math]::Round([double]$qd2.charge_need)) it needs" } else { 'the game says it can''t' }) }; Pilot-Halt "a laid cast to $name won't go: $why"; return } }
    $st0 = Cast-Status; $script:plArr0 = ''; $script:plPh0 = ''; try { $script:plArr0 = ($st0.arrival | ConvertTo-Json -Depth 6 -Compress); $script:plPh0 = ($st0.phase | ConvertTo-Json -Depth 4 -Compress) } catch {}
    # as the game's own Deploy: plot the cast and line the ship up first, then lay the Torches (the 'tr-cast' align step does that)
    $al = $null; try { $al = (Cast-Status).plot.aligned } catch {}
    if ($al -ne $true -and -not $script:plLaidTry) {
        $p = Pilot-Cmd 'cast_plot' @{ target_id = [string]$tid }
        if ($p.ok) { $script:plLaid = @{ tid = [string]$tid; ids = @($ids); n = $n }; $script:plLaidTry = $true
            $script:pl.target = [pscustomobject]@{ name = $name; item_id = [string]$tid; distance = $null }
            $script:plPhase = 'align'; $script:plT0 = $now; $script:plT1 = $now
            Pilot-Set 'tr-cast' "Lining up on $name for a laid cast"; $script:plNext = $now.AddSeconds(2); return } }
    $script:plLaid = $null; $script:plLaidTry = $false
    $r = Pilot-Cmd 'deploy_cast' @{ target_id = [string]$tid; lantern_ids = @($ids) }
    if (-not $r.ok -and (Cmd-Why $r) -match 'ReachCistern|Capacitors' -and $script:pl.direct -and -not $script:pl.direct.retried) { $script:pl.direct.retried = $true; $dx = $script:pl.direct; $dx.waits++; $dx.wait = $true; $dx.casts--; Pilot-Log 'The game refused the laid cast (Capacitors): trying once more in 10 s' 'DarkGray'; $script:pl.state = 'travel'; $script:plNext = $now.AddSeconds(10); Publish; return }
    if (-not $r.ok) { Pilot-Halt "the laid cast to $name was refused: $(Cmd-Why $r)"; return }
    $script:pl.target = [pscustomobject]@{ name = $name; item_id = [string]$tid; distance = $null }
    $script:plPhase = 'cast'; $script:plT0 = $now; $script:plT1 = $now
    Pilot-Set 'tr-cast' "Laid cast to $name with $n Cast Torch$(if ($n -ne 1) { 'es' }): charging"; $script:plNext = $now.AddSeconds(3)
}
# ---- half by hand: the game gives programs no way to add Torches to a plotted cast (its E key), so EFP Link lines the ship up
# and asks you to press E (add Cast Torches) and hold F (cast) in the game; it watches for the landing and carries on from there
function Hand-Cast($tid, $name, $now, $qd) {
    $need = ''; try { if ($qd -and $qd.wall_mw) { $need = " (it needs $([math]::Round([double]$qd.wall_mw)) MW spare, the ship has $([math]::Round([double]$qd.spare_mw)) MW)" } } catch {}
    Pilot-Log "This cast needs Cast Torches added${need}: lining up on $name first" 'Yellow'
    $st0 = Cast-Status; $script:plArr0 = ''; $script:plPh0 = ''; try { $script:plArr0 = ($st0.arrival | ConvertTo-Json -Depth 6 -Compress); $script:plPh0 = ($st0.phase | ConvertTo-Json -Depth 4 -Compress) } catch {}
    $p = Pilot-Cmd 'cast_plot' @{ target_id = [string]$tid }
    if (-not $p.ok) { Pilot-Halt "couldn't line up on ${name}: $(Cmd-Why $p)"; return }
    $script:plHand = @{ tid = [string]$tid; name = $name }
    $script:pl.target = [pscustomobject]@{ name = $name; item_id = [string]$tid; distance = $null }
    $script:plPhase = 'align'; $script:plT0 = $now; $script:plT1 = $now
    Pilot-Set 'tr-cast' "Lining up on $name"; $script:plNext = $now.AddSeconds(2)
}
# ---- step by step: one part of a straight-line cast per button, with the game's full reply in the log
function Step-Show($what, $r) { $j = ''; try { $j = $(if ($r.ok) { (@($r.data)[0] | ConvertTo-Json -Depth 6 -Compress) } else { Cmd-Why $r }) } catch { $j = [string]$_ }; if ($j.Length -gt 1500) { $j = $j.Substring(0, 1500) + '...' }; Pilot-Log "Step ${what}: $(if ($r.ok) { 'ok' } else { 'REFUSED' }) $j" $(if ($r.ok) { 'DarkGray' } else { 'Yellow' }) }
function Step-Run($w) {
    try {
        if ($script:pl.state -in $Busy) { Say 'Something is running: press Stop first' 'Yellow'; return }
        $v = $script:panel.Tag.aList; $s = if ($v.SelectedItems.Count) { $v.SelectedItems[0].Tag } else { $null }
        if (-not $s) { Say 'Pick the system in the list first' 'Yellow'; return }
        $sid = [string]$s.id; $nm = [string]$s.name; $script:pl.mode = 'travel'
        if ($w -ne 'quote' -and -not (Pilot-Ready)) { Say "The pilot program isn't allowed yet: press Travel there once and click Allow in the game, then Stop, then use the steps" 'Yellow'; return }
        $tg = { $t = Read-One 'list_cast_targets' @{}; if ($t.ok) { @(@(@($t.data)[0].targets) | Where-Object { $_ -and $_.kind -eq 'system' }) | Select-Object -First 1 } }
        switch ($w) {
            'route' { Step-Show "route (add $nm)" (Pilot-Cmd 'add_waypoint' @{ system = $sid }) }
            'quote' { $x = & $tg; if (-not $x) { Pilot-Log "Step quote: the cast view doesn't offer $nm (press Route first)" 'Yellow'; return }
                Step-Show 'quote (normal cast)' (Read-One 'get_cast_quote' @{ target_id = [string]$x.target_id })
                Step-Show 'quote (laid, 3 Torches)' (Read-One 'get_cast_quote' @{ target_id = [string]$x.target_id; lanterns = 3 })
                Step-Show 'cast status' (Read-One 'get_cast_status' @{}) }
            'align' { $x = & $tg; if (-not $x) { Pilot-Log "Step align: the cast view doesn't offer $nm (press Route first)" 'Yellow'; return }
                Step-Show "align (plot $nm)" (Pilot-Cmd 'cast_plot' @{ target_id = [string]$x.target_id }) }
            'charge' { Step-Show 'charge Torches' (Pilot-Cmd 'charge_torches' @{}) }
            'eject' { $x = & $tg; if (-not $x) { Pilot-Log "Step eject: the cast view doesn't offer $nm (press Route first)" 'Yellow'; return }
                # the fullest Torches, as charge_torches reports them
                $c = Pilot-Cmd 'charge_torches' @{}; $ids = @(); try { $cd = @($c.data)[0]; $ids = @(@($cd.torches) | Where-Object { $_ -and [double]$_.charge -ge 0.99 * [double]$_.capacity -and [double]$_.capacity -gt 0 } | Sort-Object { - [double]$_.charge } | Select-Object -First ([math]::Min([int]$cd.deployable, 3)) | ForEach-Object { [string]$_.item_id }) } catch {}
                Pilot-Log "Step eject: laying $($ids.Count) full Torch(es) $($ids -join ', ')" 'DarkGray'
                Step-Show 'cast status before' (Read-One 'get_cast_status' @{})
                Step-Show "eject (deploy_cast toward $nm)" (Pilot-Cmd 'deploy_cast' @{ target_id = [string]$x.target_id; lantern_ids = @($ids) })
                Start-Sleep -Seconds 3; Step-Show 'cast status after' (Read-One 'get_cast_status' @{}) }
            'commit' { Step-Show 'cast status before' (Read-One 'get_cast_status' @{})
                Step-Show 'commit (the cast key)' (Pilot-Cmd 'cast_commit' @{})
                Start-Sleep -Seconds 3; Step-Show 'cast status after' (Read-One 'get_cast_status' @{}) }
        }
    } catch { Say "Step ${w}: $_" 'Yellow' }
}
# ---- straight-line travel: cast toward the destination star, as far as each cast reaches, then again from where it lands
# (the system goes on your route as a waypoint, so the cast view offers it; it comes off again at the end)
function Direct-Done { try { $dx = $script:pl.direct; if ($dx -and $dx.wp) { $dx.wp = $false; Pilot-Cmd 'remove_waypoint' @{ system = $(if ($dx.id) { $dx.id } else { $dx.name }) } | Out-Null } } catch {}; $script:pl.direct = $null }
function Direct-Step($now, $cur) {
    $dx = $script:pl.direct
    if ((Sys-N $cur) -eq (Sys-N $dx.name)) { $n = $dx.casts; Direct-Done; Refresh; Pilot-Set 'done' "Arrived in $cur, casting in a straight line ($n cast$(if ($n -ne 1) { 's' }))"; return }
    $ly = $null
    if ($dx.id) { $r = Read-One 'get_jump_drive_range' @{ solar_system_id = $dx.id }; if ($r.ok) { try { $v = @($r.data)[0].distance_ly; if ($null -ne $v) { $ly = [double]$v } } catch {} } }
    $left = if ($null -ne $ly) { ' (' + ('{0:N1}' -f $ly) + ' ly to go)' } else { '' }
    if ($dx.wait) { $dx.wait = $false }
    elseif ($null -ne $ly -and $dx.casts) {
        if ($null -ne $dx.best -and $ly -ge $dx.best - 0.05) { $dx.stuck++ } else { $dx.stuck = 0 }
        if ($null -eq $dx.best -or $ly -lt $dx.best) { $dx.best = $ly }
        if ($dx.stuck -ge 2) { Pilot-Halt "two casts in a row got no closer to $($dx.name)$left"; return } }
    elseif ($null -ne $ly -and $null -eq $dx.best) { $dx.best = $ly }
    if ($dx.casts -ge 25) { Pilot-Halt "25 casts and still not at $($dx.name)$left"; return }
    if (-not $dx.wp) {
        $w = Pilot-Cmd 'add_waypoint' @{ system = $(if ($dx.id) { $dx.id } else { $dx.name }) }
        if (-not $w.ok -and (Cmd-Why $w) -notmatch 'AlreadySet') { Pilot-Halt "couldn't put $($dx.name) on your route (a cast needs it there): $(Cmd-Why $w)"; return }
        $dx.wp = $true; Pilot-Log "$($dx.name) added to your route so the cast view offers it" 'DarkGray'; $script:plNext = $now.AddSeconds(2); Publish; return }
    $t = Read-One 'list_cast_targets' @{}
    $tg = $null; if ($t.ok) { $tg = @(@(@($t.data)[0].targets) | Where-Object { $_ -and $_.kind -eq 'system' }) | Select-Object -First 1 }
    if (-not $tg) { $dx.miss++; if ($dx.miss -ge 3) { Pilot-Halt "the cast view doesn't offer $($dx.name) from here (it needs to be the last waypoint on your route)"; return }; $script:plNext = $now.AddSeconds(4); Publish; return }
    $dx.miss = 0; $dx.casts++; $script:plTry = 0; $script:plFrom = $cur
    Pilot-Log "Cast $($dx.casts): straight toward $($dx.name)$left, as far as it reaches" 'Cyan'
    Travel-Cast $tg.target_id $dx.name $now -Direct
}
function Travel-Step($now) {
    switch ($script:pl.state) {
        'travel' {
            $objs = Near-Objects
            $d = $null; if (-not ($script:pl.fleeing -or ($script:mn -and $script:mn.flee -and $script:pl.mode -eq 'mine'))) { $d = Pilot-Danger $objs -NoShips:($script:pl.mode -in @('deliver', 'mine') -and -not @($script:pl.route).Count) -Near $(if ($script:pl.mode -eq 'explore') { 0 } else { 5000 }) }; if ($d) { if (Mine-FleeIf $d $now) { return }; Pilot-Halt $d; return }
            $cur = Sys-Now; $script:pl.sys = $cur
            while (@($script:pl.route).Count -and (Sys-N @($script:pl.route)[0]) -eq (Sys-N $cur)) { $script:pl.route = @($script:pl.route | Select-Object -Skip 1) }
            if ($script:pl.direct -and $script:pl.mode -eq 'travel') { Direct-Step $now $cur; return }
            if (-not @($script:pl.route).Count) {
                $ds = $script:pl.dest
                if ($ds -and -not $ds.done -and $ds.m -and (-not $ds.sys -or (Sys-N $ds.sys) -eq (Sys-N $cur))) {
                    # a point in space: hop toward it, as far as it is
                    $ss = Read-One 'get_ship_state' @{}; $pos = $null; try { $pos = @($ss.data[0].position | ForEach-Object { [double]$_ }) } catch {}
                    if (-not $pos -or $pos.Count -ne 3) { Pilot-Halt "couldn't read your ship's position"; return }
                    $dx = $ds.m[0] - $pos[0]; $dy = $ds.m[1] - $pos[1]; $dz = $ds.m[2] - $pos[2]; $dist = [math]::Sqrt($dx * $dx + $dy * $dy + $dz * $dz)
                    if ($dist -lt 100000 -and $script:pl.mode -eq 'mine' -and $script:mn -and $script:mn.flee -and $script:mn.leg -eq 'flee') { $w = $script:mn.fleeWhy; $script:mn = $null; Refresh; Pilot-Set 'stopped' "Fled 3 light seconds out: mining stopped ($w)"; try { $script:panel.Flash() } catch {}; return }
                    if ($dist -lt 100000) { $ds.done = $true; if ($script:pl.mode -eq 'mine' -and $script:mn -and $script:mn.leg -eq 'to-site') { Mine-AtSite $now; return }; if ($script:pl.mode -in @('deliver', 'mine')) { Deliver-Arrived $now; return }; Refresh; Pilot-Set 'done' "Arrived at $($ds.name) in $cur ($([math]::Round($dist / 1000)) km off)"; return }
                    if ($script:plTry -ge 3) { Pilot-Halt "couldn't reach $($ds.name) in 3 casts (still $([math]::Round($dist / 1000)) km off)"; return }
                    Travel-Cast 0 $ds.name $now @{ target_id = 0; distance = [math]::Round($dist); x = $ds.m[0]; y = $ds.m[1]; z = $ds.m[2] }; return }
                if ($ds -and -not $ds.done -and (-not $ds.sys -or (Sys-N $ds.sys) -eq (Sys-N $cur))) {
                    $me = @($objs | Where-Object { [string]$_.item_id -eq [string]$ds.target_id }) | Select-Object -First 1
                    if ($me -and [double]$me.distance -lt 150000) { $ds.done = $true; if ($script:pl.mode -eq 'mine') { Mine-AtSite $now; return }; Refresh; Pilot-Set 'done' "Arrived at $($ds.name) in $cur"; return }
                    if ($script:plTry -ge 3) { Pilot-Halt "couldn't reach $($ds.name) in 3 casts"; return }
                    Travel-Cast $ds.target_id $ds.name $now; return }
                Refresh; Pilot-Set 'done' "Arrived in $cur"; return }
            $nx = [string]@($script:pl.route)[0]
            # the stargate to the next system: the game names it "Stargate (NEXT)"
            $gate = @($objs | Where-Object { ($_.group_name -eq 'Stargate' -or $_.type_name -match 'Stargate' -or $_.name -match '^Stargate') -and (Sys-N $_.name).Contains((Sys-N $nx)) }) | Sort-Object { [double]$_.distance } | Select-Object -First 1
            if (-not $gate) { Pilot-Halt "no stargate to $nx is in sight in $cur (the map may know a link the game doesn't list from here)"; return }
            $gd = [double]$gate.distance; $script:pl.target = [pscustomobject]@{ name = [string]$gate.name; item_id = [string]$gate.item_id; distance = $gd }
            if ($gd -le 2400) {
                $r = Pilot-Cmd 'jump' @{ ball_id = [string]$gate.item_id }
                if (-not $r.ok) { $why = Cmd-Why $r
                    if ($why -match 'system_loading|Loading|Traffic Control' -and $script:plTry -lt 6) { $script:plTry++; Pilot-Log "The gate isn't ready ($why): trying again in 10 s" 'Yellow'; $script:plNext = $now.AddSeconds(10); return }
                    if ($why -match 'scope_denied') { Pilot-Halt "$($gate.name) is a player's gate that charges your wallet: jump it yourself"; return }
                    Pilot-Halt "the jump to $nx was refused: $why"; return }
                $dd = @($r.data)[0]; $pq = ''; try { if ($dd.prompt_id) { $pq = [string]$dd.question; if (-not $pq) { $pq = 'a question' } } } catch {}
                if ($pq) { Pilot-Halt "the game asks before jumping to ${nx}: `"$pq`" Answer it in the game yourself, then press Go again"; return }
                $script:plTry = 0; $script:plFrom = $cur; $script:plT0 = $now
                Pilot-Set 'tr-jump' "Jumping to $nx"; $script:plNext = $now.AddSeconds(4); return }
            if ($gd -le 200000) {
                $r = Pilot-Cmd 'fly_to' @{ ball_id = [string]$gate.item_id; distance = 1200 }
                if (-not $r.ok) { Pilot-Halt "couldn't fly the last $([math]::Round($gd / 1000)) km to $($gate.name): $(Cmd-Why $r)"; return }
                $script:plT0 = $now; Pilot-Set 'tr-close' "Flying the last $([math]::Round($gd / 1000)) km to $($gate.name)"; $script:plNext = $now.AddSeconds(3); return }
            if ($script:plTry -ge 3) { Pilot-Halt "couldn't get near $($gate.name) in 3 casts"; return }
            Travel-Cast $gate.item_id ([string]$gate.name) $now
        }
        'tr-cast' {
            $objs = Near-Objects
            $d = $null; if (-not ($script:pl.fleeing -or ($script:mn -and $script:mn.flee -and $script:pl.mode -eq 'mine'))) { $d = Pilot-Danger $objs -NoShips:($script:pl.mode -in @('deliver', 'mine') -and -not @($script:pl.route).Count) -Near $(if ($script:pl.mode -eq 'explore') { 0 } else { 5000 }) }; if ($d) { if (Mine-FleeIf $d $now) { return }; Pilot-Halt $d; return }
            $s = Cast-Status; $t = $script:pl.target
            if ($script:plPhase -eq 'align') {
                $al = $null; try { $al = $s.plot.aligned } catch {}
                if ($al -eq $true -and $script:plHand) { $script:plT0 = $now; $c0 = 0; try { $c0 = [math]::Round([double]$s.plot.quote.charge_held) } catch {}
                    Pilot-Set 'tr-hand' "Ready for $($script:plHand.name) (Capacitors $c0 MJ). In the game: open the map, select $($script:plHand.name), press F (Lock cast vector), then E to add Cast Torches and hold F. EFP Link watches and carries on after"
                    try { [System.Media.SystemSounds]::Asterisk.Play() } catch {}; $script:plNext = $now.AddSeconds(3); return }
                if ($al -eq $true -and $script:plLaid) { $L = $script:plLaid; Torch-Cast $L.tid $t.name $now $null; return }
                if ($al -eq $true) {
                    $r = Pilot-Cmd 'cast_commit' @{}
                    if (-not $r.ok) { Pilot-Halt "the cast to $($t.name) didn't go: $(Cmd-Why $r)"; return }
                    $script:plPhase = 'cast'; $script:plT1 = $now; Pilot-Set 'tr-cast' "Casting to $($t.name): charging"; $script:plNext = $now.AddSeconds(3); return }
                if ($s -and -not $s.plotted) { Pilot-Halt 'the cast was cancelled in the game'; return }
                if (($now - $script:plT0).TotalSeconds -gt 90) { Pilot-Halt "didn't line up on $($t.name) in 90 s"; return }
                Publish; $script:plNext = $now.AddSeconds(2); return }
            $arr = ''; try { $arr = ($s.arrival | ConvertTo-Json -Depth 6 -Compress) } catch {}
            $phj = ''; try { $phj = ($s.phase | ConvertTo-Json -Depth 4 -Compress) } catch {}
            if ($s -and $arr -eq $script:plArr0) {
                if ($phj -match 'stopped') { Pilot-Halt 'the cast was cancelled in the game'; return }
                if (-not $s.charging -and -not $s.plotted -and $phj -eq $script:plPh0 -and ($now - $script:plT1).TotalSeconds -gt 30) { Pilot-Halt 'the cast was cancelled in the game'; return } }
            if ($arr -and $arr -ne 'null' -and $arr -ne $script:plArr0) {
                $txt = ''; try { $txt = [string]$s.arrival.text } catch {}; $script:plTry++
                if ([string]$s.arrival.outcome -eq 'locus') { Locus-Caught; Pilot-Halt "CAUGHT by a Locus trap ($txt): someone may be waiting here. Press FLEE to get away"; try { [System.Media.SystemSounds]::Exclamation.Play() } catch {}; return }
                Pilot-Log "Arrived: $txt" 'DarkGray'; $script:pl.state = 'travel'; $script:plNext = $now.AddSeconds(3); Publish; return }
            if ($script:pl.direct -and $script:plPhase -eq 'cast') { $c2 = Sys-Now; if ($c2 -and (Sys-N $c2) -ne (Sys-N $script:plFrom)) { Pilot-Log "Landed in $c2" 'DarkGray'; $script:pl.state = 'travel'; $script:plNext = $now.AddSeconds(4); Publish; return } }
            if (($now - $script:plT1).TotalSeconds -gt 300) { Pilot-Halt "the cast to $($t.name) didn't finish in 5 minutes"; return }
            Publish; $script:plNext = $now.AddSeconds(3)
        }
        'tr-hand' {
            $c2 = Sys-Now
            if ($c2 -and (Sys-N $c2) -ne (Sys-N $script:plFrom)) { $script:plHand = $null; Pilot-Log "Landed in $c2" 'DarkGray'; $script:pl.state = 'travel'; $script:plNext = $now.AddSeconds(4); Publish; return }
            $s = Cast-Status
            $arr = ''; try { $arr = ($s.arrival | ConvertTo-Json -Depth 6 -Compress) } catch {}
            if ($arr -and $arr -ne 'null' -and $arr -ne $script:plArr0) { $txt = ''; try { $txt = [string]$s.arrival.text } catch {}; $script:plHand = $null; Pilot-Log "Cast came down: $txt" 'DarkGray'; $script:pl.state = 'travel'; $script:plNext = $now.AddSeconds(4); Publish; return }
            $phj = ''; try { $phj = ($s.phase | ConvertTo-Json -Depth 4 -Compress) } catch {}
            if (($s -and $s.charging) -or ($phj -and $phj -ne 'null' -and $phj -ne $script:plPh0)) { if ($script:pl.msg -notmatch '^Casting') { Pilot-Set 'tr-hand' "Casting to $($script:plHand.name)..." } }
            if (($now - $script:plT0).TotalSeconds -gt 600) { Pilot-Halt "no cast to $($script:plHand.name) in 10 minutes"; return }
            Publish; $script:plNext = $now.AddSeconds(3)
        }
        'tr-close' {
            $objs = Near-Objects
            $d = $null; if (-not ($script:pl.fleeing -or ($script:mn -and $script:mn.flee -and $script:pl.mode -eq 'mine'))) { $d = Pilot-Danger $objs -NoShips:($script:pl.mode -in @('deliver', 'mine') -and -not @($script:pl.route).Count) -Near $(if ($script:pl.mode -eq 'explore') { 0 } else { 5000 }) }; if ($d) { if (Mine-FleeIf $d $now) { return }; Pilot-Halt $d; return }
            $t = $script:pl.target; $g = @($objs | Where-Object { [string]$_.item_id -eq [string]$t.item_id }) | Select-Object -First 1
            if ($g) { $t.distance = [double]$g.distance }
            if ($g -and [double]$g.distance -le 2400) { $script:plTry = 0; $script:pl.state = 'travel'; $script:plNext = $now; return }
            if (($now - $script:plT0).TotalSeconds -gt 180) { Pilot-Halt "didn't get within 2.5 km of $($t.name) in 3 minutes"; return }
            Publish; $script:plNext = $now.AddSeconds(2)
        }
        'tr-jump' {
            $cur = Sys-Now
            if ($cur -and (Sys-N $cur) -ne (Sys-N $script:plFrom)) {
                $script:pl.hops += [ordered]@{ from = $script:plFrom; to = $cur; at = (Get-Date).ToString('HH:mm:ss') }
                $script:pl.route = @($script:pl.route | Select-Object -Skip 1); $script:plTry = 0; $script:pl.target = $null
                Refresh; Pilot-Set 'travel' "In $cur$(if (@($script:pl.route).Count) { ": $(@($script:pl.route).Count) jump(s) to go" })"; $script:plNext = $now.AddSeconds(6); return }
            if (($now - $script:plT0).TotalSeconds -gt 90) { Pilot-Halt "the jump didn't land in 90 s (still in $cur)"; return }
            Publish; $script:plNext = $now.AddSeconds(3)
        }
    }
}
# ---- go: fly alongside one thing nearby and dock at it, undock, or loot it (from the panel). Uses 'EFP Planner Courier'.
$script:go = $null
function Go-Start($kind, $ball, $name) {
    if ($script:pl.state -in $Busy) { Say 'Something is already running: stop it first' 'Yellow'; return }
    $script:dv = $null; $script:mn = $null; $script:pl.mode = 'go'; $script:pl.route = @(); $script:pl.hops = @(); $script:pl.dest = $null; $script:pl.done = @(); $script:pl.skipped = @(); $script:pl.target = $null
    $script:pl.started = (Get-Date).ToString('HH:mm:ss'); $script:plT0 = Get-Date; $script:plNext = Get-Date; $script:plVit = $null   # damage is judged from now, not from an earlier run
    $script:go = @{ kind = $kind; ball = [string]$ball; name = [string]$name; flying = $false; asked = $false; closer = $false }
    $what = switch ($kind) { 'dock' { "Docking at $name" } 'undock' { 'Undocking' } 'loot' { "Looting $name" } }
    if (Pilot-Ready -Fresh) { Pilot-Set 'go-step' $what } else { Pair-Pilot }
}
function Go-Step($now) {
    $g = $script:go; if (-not $g) { Pilot-Set 'done' ''; return }
    if ($g.kind -eq 'undock') {
        if (-not $g.asked) { $r = Pilot-Cmd 'undock' @{}; if (-not $r.ok) { Pilot-Halt "couldn't undock: $(Cmd-Why $r)"; return }; $g.asked = $true; $script:plNext = $now.AddSeconds(3); return }
        $dk = $null; try { $dk = @((Read-One 'get_dock_status' @{}).data)[0] } catch {}
        if ($dk -and $dk.docked) { if (($now - $script:plT0).TotalSeconds -gt 60) { Pilot-Halt "didn't undock in a minute"; return }; $script:plNext = $now.AddSeconds(2); return }
        Refresh; Pilot-Set 'done' 'Undocked'; return
    }
    $objs = Near-Objects
    $dg = Pilot-Danger $objs -NoShips; if ($dg) { Pilot-Halt $dg; return }
    $o = @($objs | Where-Object { [string]$_.ball_id -eq $g.ball -or [string]$_.item_id -eq $g.ball }) | Select-Object -First 1
    if (-not $o) { Pilot-Halt "$($g.name) isn't in sight any more"; return }
    $d = [double]$o.distance; $near = if ($g.kind -eq 'dock') { 240 } elseif ($g.closer) { 400 } else { 2000 }
    $script:pl.target = [pscustomobject]@{ name = $g.name; item_id = $g.ball; distance = $d }
    if ($d -gt $near -and -not $g.asked) {
        if (($now - $script:plT0).TotalSeconds -gt 240) { Pilot-Halt "didn't get alongside $($g.name) in 4 minutes"; return }
        if (-not $g.flying) { $r = Pilot-Cmd 'fly_to' @{ ball_id = [string]$o.ball_id; distance = $(if ($g.kind -eq 'dock') { 120 } else { [math]::Max(100, $near / 2) }) }; if (-not $r.ok) { Pilot-Halt "couldn't fly to $($g.name): $(Cmd-Why $r)"; return }; $g.flying = $true }
        Publish; $script:plNext = $now.AddSeconds(2); return
    }
    if ($g.kind -eq 'dock') {
        $dk = $null; try { $dk = @((Read-One 'get_dock_status' @{}).data)[0] } catch {}
        if ($dk -and $dk.docked) { Refresh; Pilot-Set 'done' "Docked at $($g.name)"; return }
        if (-not $g.asked) { $r = Dock-At ([string]$o.ball_id) ([string]$g.name); if (-not $r.ok) { Pilot-Halt "couldn't dock at $($g.name): $($r.why)"; return }; $g.asked = $true; $script:plT0 = $now; Pilot-Set 'go-step' "Docking at $($g.name)"; $script:plNext = $now.AddSeconds(3); return }
        $ap = ''; try { $ap = [string]$dk.approach.state } catch {}
        if ($ap -in @('blocked', 'cannot_move', 'timed_out', 'cancelled', 'failed')) { Pilot-Halt "docking at $($g.name) ended: $ap"; return }
        if (($now - $script:plT0).TotalSeconds -gt 120) { Pilot-Halt "didn't dock at $($g.name) in 2 minutes"; return }
        $script:plNext = $now.AddSeconds(2); return
    }
    if ($g.kind -eq 'loot') {
        $r = Pilot-Cmd 'loot' @{ ball_id = [string]$o.ball_id }
        if ($r.ok) { Refresh; $n = 0; try { $n = @(@($r.data)[0].items).Count } catch {}; Pilot-Set 'done' "Looted $($g.name)$(if ($n) { ": $n stack(s) into your cargo" })"; return }
        $why = Cmd-Why $r
        if ($why -match 'too_far' -and -not $g.closer) { $g.closer = $true; $g.flying = $false; $script:plT0 = $now; Pilot-Log "Too far to loot $($g.name): moving closer" 'DarkGray'; $script:plNext = $now.AddSeconds(1); return }
        Pilot-Halt "couldn't loot $($g.name): $why"; return
    }
}
function Pilot-Step {
    $now = Get-Date; if ($now -lt $script:plNext) { return }
    if ($script:pl.state -eq 'dl-xfer') { Deliver-Xfer $now; return }
    if ($script:pl.state -eq 'mn-mine') { Mine-Step $now; return }
    if ($script:pl.state -eq 'go-step') { Go-Step $now; return }
    if ($script:pl.state -in @('travel', 'tr-cast', 'tr-close', 'tr-jump', 'tr-hand')) { Travel-Step $now; return }
    switch ($script:pl.state) {
        'pairing' {
            # check again on a fresh connection (once the pairing has finished, or every 10 s)
            $paired = $script:plPair -and $script:plPair.HasExited
            if ($paired -or -not $script:plPair -or (($now - $script:plPairUntil.AddMinutes(-3)).TotalSeconds % 10) -lt 5) {
                if (Pilot-Ready -Fresh) { if ($script:pl.mode -eq 'mine') { Mine-Leg (Get-Date) } elseif ($script:pl.mode -eq 'deliver') { if ($script:dv) { Deliver-Leg (Get-Date) } else { Pilot-Set 'done' "Allowed. Press 'Set the dApp links' again" } } elseif ($script:pl.mode -eq 'travel') { Pilot-Set 'travel' 'Allowed. Setting off' } elseif ($script:pl.mode -eq 'go') { $script:plT0 = Get-Date; Pilot-Set 'go-step' 'Allowed. Setting off' } else { Pilot-Set 'next' "Allowed. Exploring $($script:pl.sys)" }; $script:plNext = $now; return }
                if ($paired) { Say "  pairing finished; the game says: $($script:plWhy)" 'DarkGray' }
            }
            if ($now -gt $script:plPairUntil) { Pilot-Set 'error' "Not allowed yet: $($script:plWhy). Press $(if ($script:pl.mode -eq 'explore') { 'Explore' } else { 'Go' }) to try again."; return }
            $script:plNext = $now.AddSeconds(5)
        }
        'next' {
            $objs = Near-Objects
            $d = Pilot-Danger $objs; if ($d) { Pilot-Halt $d; return }
            # the sites: the game's own asteroid fields (owner 1) that a cast can aim at; a site is its cast target_id
            $sites = @{}; foreach ($o in $objs) { if (Is-Site $o) { $sites[[string]$o.item_id] = $o } }
            $script:pl.total = $sites.Count
            $seen = @($script:pl.done + $script:pl.skipped | ForEach-Object { [string]$_.item_id })
            if (-not $script:plRetry) { $script:plRetry = @() }
            if (-not $script:plBlock) { $script:plBlock = @{} }
            $from = if (@($script:pl.done).Count) { [string]@($script:pl.done)[-1].item_id } else { 'start' }
            # a site right where the ship is (casts aren't offered under 10 km) is read straight away
            $here = @($sites.Values | Where-Object { [double]$_.distance -lt 150000 -and $seen -notcontains [string]$_.item_id } | Sort-Object { [double]$_.distance }) | Select-Object -First 1
            if ($here) { $script:pl.target = [pscustomobject]@{ name = (Site-Name $here); item_id = [string]$here.item_id; distance = [double]$here.distance }; $script:pl.state = 'reading'; $script:plNext = $now; Publish; return }
            $all = @(Cast-Targets | Where-Object { $_.kind -eq 'site' -and $sites.ContainsKey([string]$_.target_id) })
            $tg = @($all | Where-Object { $seen -notcontains [string]$_.target_id } | Sort-Object { [double]$_.distance })
            if (-not $tg.Count -and @($script:plRetry).Count) {   # broke short earlier: try those once more, from here
                $rt = @($script:plRetry); $script:plRetry = @(); $script:plRetried = @($script:plRetried) + $rt
                $script:pl.skipped = @($script:pl.skipped | Where-Object { -not $_.retry })
                # only from a different spot: from the same one the same thing is still in the way
                $tg = @($all | Where-Object { $rt -contains [string]$_.target_id -and $script:plBlock[[string]$_.target_id] -ne $from } | Sort-Object { [double]$_.distance })
                foreach ($x in $rt) { if (-not @($tg | Where-Object { [string]$_.target_id -eq $x }).Count) { $nm = @($all | Where-Object { [string]$_.target_id -eq $x } | ForEach-Object { $_.name })[0]
                    $script:pl.skipped += [ordered]@{ name = $nm; item_id = $x; why = 'something big is in the line of sight (a sun, planet...) from every spot tried' } } } }
            if (-not $tg.Count) {
                if (-not $script:pl.total) { Pilot-Set 'done' "No asteroid sites in sight in $($script:pl.sys) (NPC-held fields are skipped)"; return }
                $sk = @($script:pl.skipped); $skt = if ($sk.Count) { "; $($sk.Count) couldn't be reached (first: $($sk[0].name): $($sk[0].why))" } else { '' }
                Refresh; Pilot-Set 'done' "Done: $(@($script:pl.done).Count) of $($script:pl.total) site(s) read in $($script:pl.sys)$skt"; return }
            $c = $tg[0]; $t = [pscustomobject]@{ name = [string]$c.name; item_id = [string]$c.target_id; distance = [double]$c.distance }
            $script:pl.target = $t; $ls = [math]::Round([double]$c.distance / 299792458, 1)
            # ask the game first whether the cast can go (fuel, power, heat, the Emitters settling...)
            $q = Read-One 'get_cast_quote' @{ target_id = [string]$c.target_id }
            if ($q.ok) { $qd = @($q.data)[0]
                $wait = 0; foreach ($w in @($qd.settle_left_s, $qd.cooldown_s)) { if ($w -ne $null -and [double]$w -gt $wait) { $wait = [double]$w } }
                if (-not $qd.castable) {
                    if ($wait -gt 0 -and $wait -le 240) { Pilot-Log "Waiting $([math]::Ceiling($wait)) s before casting to $($t.name) (Emitters settling / cooling)" 'DarkGray'; $script:plNext = $now.AddSeconds([math]::Ceiling($wait) + 1); Publish; return }
                    $why = [string]$qd.why_not; if (-not $why) { $why = 'the game says it can''t cast there now' }
                    if ($qd.fuel_short -or $qd.no_generator -or $qd.walled) { Pilot-Halt "can't cast: $why"; return }
                    Pilot-Skip $why; return }
                $arrP = $null; try { if ($null -ne $qd.arrival -and $qd.arrival -is [ValueType]) { $arrP = [double]$qd.arrival } } catch {}
                if ($qd.break_warning) { Pilot-Log "$($t.name): the game gives this cast $(if ($null -ne $arrP) { "a $([math]::Round(100 * $arrP))% chance to arrive whole" } else { 'a warning' })$(if ($qd.warning) { " ($($qd.warning))" })" 'Yellow' }
                # sure to break from here (arrival 0: something big in the line): leave it for later, from another spot
                if ($null -ne $arrP -and $arrP -le 0 -and -not (@($script:plRetried) -contains [string]$c.target_id)) {
                    $script:pl.skipped += [ordered]@{ name = $t.name; item_id = [string]$c.target_id; why = 'line of sight blocked'; retry = $true }; $script:plBlock[[string]$c.target_id] = $from; $script:plRetry = @($script:plRetry) + [string]$c.target_id
                    Pilot-Log "Leaving $($t.name) for later: something is in the line of sight from here" 'DarkGray'; $script:pl.target = $null; $script:plNext = $now.AddSeconds(1); return }
            }
            $st0 = Cast-Status; $script:plArr0 = ''; $script:plPh0 = ''; try { $script:plArr0 = ($st0.arrival | ConvertTo-Json -Depth 6 -Compress); $script:plPh0 = ($st0.phase | ConvertTo-Json -Depth 4 -Compress) } catch {}
            $r = Pilot-Cmd 'cast_plot' @{ target_id = [string]$c.target_id }
            if (-not $r.ok) { $why = Cmd-Why $r
                if ($why -match 'held_still|system_loading|not_in_space' -and $script:plTry -lt 3) { $script:plTry++; Pilot-Log "Can't plot to $($t.name) yet ($why): trying again in 10 s" 'Yellow'; $script:plNext = $now.AddSeconds(10); return }
                if ($why -match 'NoCastingVector') { Pilot-Halt "no Cast Vector Controller with Emitters online"; return }
                Pilot-Skip $why; return }
            $script:plPhase = 'align'; $script:plT0 = $now; $script:plArrived = $false
            Pilot-Set 'moving' "Casting to $($t.name) ($ls ls): turning onto the plot (Esc in the game cancels and stops Exploring)"; $script:plNext = $now.AddSeconds(2)
        }
        'moving' {
            $objs = Near-Objects
            $d = Pilot-Danger $objs; if ($d) { Pilot-Halt $d; return }
            $s = Cast-Status; $t = $script:pl.target
            if ($script:plPhase -eq 'align') {
                $al = $null; try { $al = $s.plot.aligned } catch {}
                if ($al -eq $true) {
                    $r = Pilot-Cmd 'cast_commit' @{}
                    if (-not $r.ok) { Pilot-Skip (Cmd-Why $r); return }
                    $cs = ''; try { $cs = [string]@($r.data)[0].charge_s } catch {}
                    $script:plPhase = 'cast'; $script:plT1 = $now
                    Pilot-Set 'moving' "Casting to $($t.name): charging$(if ($cs) { " ($([math]::Round([double]$cs)) s)" })"; $script:plNext = $now.AddSeconds(3); return }
                if ($s -and -not $s.plotted) { Pilot-Halt 'the cast was cancelled in the game'; return }
                if (($now - $script:plT0).TotalSeconds -gt 90) { Pilot-Skip "didn't line up on the plot in 90 s"; return }
                Publish; $script:plNext = $now.AddSeconds(2); return
            }
            $arr = ''; try { $arr = ($s.arrival | ConvertTo-Json -Depth 6 -Compress) } catch {}
            # Esc in the game aborts the charge: phase reads 'stopped' (or nothing moves on at all)
            $phj = ''; try { $phj = ($s.phase | ConvertTo-Json -Depth 4 -Compress) } catch {}
            if (-not $script:plArrived -and $s -and $arr -eq $script:plArr0) {
                if ($phj -match 'stopped') { Pilot-Halt 'the cast was cancelled in the game'; return }
                if (-not $s.charging -and -not $s.plotted -and $phj -eq $script:plPh0 -and ($now - $script:plT1).TotalSeconds -gt 30) { Pilot-Halt 'the cast was cancelled in the game'; return } }
            if ($script:plArrived -or ($arr -and $arr -ne 'null' -and $arr -ne $script:plArr0)) {
                $o = $s.arrival; $txt = ''; try { $txt = [string]$o.text } catch {}
                # are we really there? A cast breaks when something big is in its line (a sun, a planet...): the ship hits it and comes down short
                $me = @($objs | Where-Object { [string]$_.item_id -eq [string]$t.item_id }) | Select-Object -First 1
                $far = if ($me) { [double]$me.distance } else { 0 }
                if ($far -gt 150000) {
                    $script:plTry++
                    Pilot-Log "$txt - something was in the way; still $([math]::Round($far / 299792458, 2)) ls from $($t.name). Will try it again from another site" 'Yellow'
                    $script:plBlock[[string]$t.item_id] = $from
                    $script:pl.target = $null
                    if (-not (@($script:plRetried) -contains [string]$t.item_id)) { $script:pl.skipped += [ordered]@{ name = $t.name; item_id = [string]$t.item_id; why = 'line of sight blocked'; retry = $true }; $script:plRetry = @($script:plRetry) + [string]$t.item_id }
                    else { $script:pl.skipped += [ordered]@{ name = $t.name; item_id = [string]$t.item_id; why = "line of sight blocked from two spots ($txt)" } }
                    $script:pl.state = 'next'; $script:plNext = $now.AddSeconds(3); Publish; return }
                $script:plTry = 0; Pilot-Log "Arrived: $txt" 'DarkGray'
                $script:pl.state = 'reading'; $script:plNext = $now.AddSeconds(3); Publish; return }
            if (($now - $script:plT1).TotalSeconds -gt 300) { Pilot-Skip "the cast didn't finish in 5 minutes"; return }
            Publish; $script:plNext = $now.AddSeconds(3)
        }
        'reading' {
            Refresh
            $t = $script:pl.target; $nr = @($script:reads['rock_analysis'].data).Count
            $script:pl.done += [ordered]@{ name = $t.name; item_id = [string]$t.item_id; at = (Get-Date).ToString('yyyy-MM-dd HH:mm'); rocks = $nr }
            # sites of the same field around here count as read too
            foreach ($o in @($script:reads['list_nearby'].data[0].objects | Where-Object { (Is-Site $_) -and [double]$_.distance -lt 150000 })) {
                $id = [string]$o.item_id; if (-not (@($script:pl.done | ForEach-Object { $_.item_id }) -contains $id)) { $script:pl.done += [ordered]@{ name = (Site-Name $o); item_id = $id; at = (Get-Date).ToString('yyyy-MM-dd HH:mm'); rocks = 0; near = $t.name } }
            }
            $script:pl.target = $null
            Pilot-Set 'next' "Read $($t.name): $nr asteroid(s)"; $script:plNext = $now.AddSeconds(2)
        }
    }
}

# ---- events: "ghostprotocol events" prints one JSON line per event
$script:ev = $null; $script:evTask = $null; $script:evRetry = Get-Date
# EFP Link's own files live in one folder of their own: C:\Users\<you>\EFP Link (they used to sit in the EFP Link folder;
# the ones still needed are moved over once, by themselves). README.txt in that folder says what each file is.
$oldDl = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads'; if (-not (Test-Path $oldDl)) { $oldDl = [Environment]::GetFolderPath('Desktop') }
$dl = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'EFP Link'
try { New-Item -ItemType Directory -Force -Path $dl | Out-Null } catch {}
if (-not (Test-Path $dl)) { $dl = $oldDl }
function Data-Readme {
    $t = @(
        'EFP Link files (made by EFP Link, kept on this PC only)',
        '',
        'Needed (keep these):',
        '  efp_link_settings.json   your EFP Link settings (Settings tab, fuel type, list sizes...)',
        '  efp-link.ico             EFP Link''s icon (the panel, the tray and the desktop shortcut use it)',
        '  efp_spots.json           your hubs, mining spots and saved spots',
        '  efp_marks.json           Red / Yellow / Green marks and notes on targets',
        '  efp_standings.json       pilots and tribes you set Hostile or Friendly',
        '  efp_star_classes.json    star colours read from the game (re-read if deleted)',
        '  efp_locus_seen.json      where a Locus caught you (Evade Locus avoids those ways)',
        '  efp_types.json           the game''s public list of item types (re-downloaded weekly if deleted)',
        '  efp_ship_ports.json      your ship''s hull join points, read next to an assembly (the fitter turns sections by them)',
        '  efp_map_backlog.jsonl    readings made while no planner/map page was open; the map catches up and empties it',
        '',
        'Logs (safe to delete, they start again):',
        '  efp_link_log.jsonl       what the game reported (holds your locations: keep it private)',
        '  efp_pilot_log.txt        travel, mining and courier steps',
        '',
        'Made only when something is checked (safe to delete):',
        '  efp_ship_dump.json, efp_dock_dump.json, efp_dock_dump_prev.json, efp_dock_ports.json, efp_pve_dump.json',
        '',
        'Also used: %LOCALAPPDATA%\EFP\character.txt (the character EFP Link reads).',
        '',
        'No longer used (from the old game helper, safe to delete from Downloads): efp_cargo.json, efp_pilot_commands.json, gp_dump.json.',
        'Never delete efp-key-backup.json if you have one: that is your tribe map key backup from the website, not an EFP Link file.'
    )
    try { [System.IO.File]::WriteAllText((Join-Path $dl 'README.txt'), ($t -join "`r`n")) } catch {}
}
function Data-Move {
    $script:dataMoved = @()
    if ($dl -ne $oldDl -and (Test-Path $oldDl)) {
        foreach ($n in @('efp_link_settings.json', 'efp_spots.json', 'efp_marks.json', 'efp_standings.json', 'efp_star_classes.json', 'efp_locus_seen.json', 'efp_types.json', 'efp_link_log.jsonl', 'efp_pilot_log.txt')) {
            $a = Join-Path $oldDl $n; $b = Join-Path $dl $n
            if ((Test-Path -LiteralPath $a) -and -not (Test-Path -LiteralPath $b)) { try { Move-Item -LiteralPath $a -Destination $b -ErrorAction Stop; $script:dataMoved += $n } catch {} }
        }
    }
    Data-Readme
}
Data-Move
if ($script:dataMoved.Count) { Say "Moved $($script:dataMoved.Count) EFP Link files from Downloads to $dl (see README.txt there)" 'DarkGray' }

# ---- the map backlog: readings made while no planner or map page is reading live are kept here, in order, with the time
# they were read in the game; the next page that goes live replays them into the map and they are removed (5 MB at most)
$script:webAt = [datetime]::MinValue; $script:blKey = ''; $script:blFile = Join-Path $dl 'efp_map_backlog.jsonl'; $script:blN = 0
try { if (Test-Path -LiteralPath $script:blFile) { $script:blN = @(Get-Content -LiteralPath $script:blFile -Encoding UTF8 | Where-Object { $_ }).Count } } catch {}
function Backlog-Add {
    if (-not $script:blFile -or -not $script:sysKey) { return }
    if (((Get-Date) - $script:webAt).TotalSeconds -lt 60) { $script:blKey = ''; return }   # a page is live: it saves this itself
    $r = $script:reads; $pk = ''
    try { $p = $r['get_ship_state'].data[0]; if ($p.warp_phase -or [double]$p.speed -gt 5) { return }; $pk = (@($p.position) | ForEach-Object { [math]::Round([double]$_ / 5e6) }) -join ',' } catch { return }
    $sig = ''; try { $sig = (@('rock_analysis', 'list_signatures', 'list_overview') | ForEach-Object { if ($r.Contains($_)) { ConvertTo-Json -InputObject $r[$_] -Depth 30 -Compress } }) -join '|' } catch {}
    $md5 = [System.Security.Cryptography.MD5]::Create(); $h = [BitConverter]::ToString($md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($sig))).Replace('-', '')
    $k = "$($script:sysKey)@$pk#$h"; if ($k -eq $script:blKey) { return }; $script:blKey = $k
    $o = [ordered]@{ id = [DateTime]::UtcNow.Ticks.ToString(); when = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); sysKey = $script:sysKey; reads = [ordered]@{} }
    foreach ($n in @('get_map_info', 'get_ship_state', 'get_system_map', 'list_known_systems', 'list_nearby', 'list_overview', 'list_signatures', 'rock_analysis')) { if ($r.Contains($n)) { $o.reads[$n] = $r[$n] } }
    try {
        Add-Content -LiteralPath $script:blFile -Value ($o | ConvertTo-Json -Depth 30 -Compress) -Encoding UTF8; $script:blN++
        if ((Get-Item -LiteralPath $script:blFile).Length -gt 5MB) {   # too big: the oldest readings go first
            $ls = @(Get-Content -LiteralPath $script:blFile -Encoding UTF8 | Where-Object { $_ }); $tot = 0; $keep = New-Object System.Collections.ArrayList
            for ($i = $ls.Count - 1; $i -ge 0; $i--) { $tot += $ls[$i].Length; if ($tot -gt 4MB) { break }; [void]$keep.Insert(0, $ls[$i]) }
            [System.IO.File]::WriteAllLines($script:blFile, [string[]]$keep, (New-Object System.Text.UTF8Encoding($false))); $script:blN = $keep.Count
        }
    } catch {}
}
function Backlog-Get { try { if (Test-Path -LiteralPath $script:blFile) { return @(Get-Content -LiteralPath $script:blFile -Encoding UTF8 | Where-Object { $_ } | Select-Object -First 10) } } catch {}; return @() }
function Backlog-Done($upto) {
    try { if (-not (Test-Path -LiteralPath $script:blFile)) { return }
        $ls = @(Get-Content -LiteralPath $script:blFile -Encoding UTF8 | Where-Object { $_ }); $cut = -1
        for ($i = 0; $i -lt $ls.Count; $i++) { if ($ls[$i].Contains('"id":"' + $upto + '"')) { $cut = $i; break } }
        if ($cut -lt 0) { return }; $rest = @($ls | Select-Object -Skip ($cut + 1))
        if ($rest.Count) { [System.IO.File]::WriteAllLines($script:blFile, [string[]]$rest, (New-Object System.Text.UTF8Encoding($false))) } else { Remove-Item -LiteralPath $script:blFile -ErrorAction SilentlyContinue }
        $script:blN = $rest.Count } catch {}
}
$logFile = Join-Path $dl 'efp_link_log.jsonl'
function Start-Events {
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $script:exe
        $psi.Arguments = "events --program `"$Program`" --character `"$script:char`""
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $script:ev = [System.Diagnostics.Process]::Start($psi)
        $script:evErr = $script:ev.StandardError.ReadToEndAsync()
        $script:evTask = $script:ev.StandardOutput.ReadLineAsync()
        Say 'Listening for game events.' 'Cyan'
    } catch { Say "Couldn't start the event stream: $_ (reading every minute instead)" 'Yellow'; $script:ev = $null }
}
function Event-Name($m) {
    foreach ($p in @('event', 'name', 'type')) { if ($m.$p -is [string]) { return $m.$p } }
    if ($m.params) { foreach ($p in @('event', 'name')) { if ($m.params.$p -is [string]) { return $m.params.$p } } }
    return '?'
}

# ---- the local web door, only on 127.0.0.1
$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
function Serve($client) {
    try {
        $client.ReceiveTimeout = 2000; $client.SendTimeout = 4000
        $s = $client.GetStream(); $rd = New-Object System.IO.StreamReader($s, [System.Text.Encoding]::ASCII, $false, 4096, $true)
        $first = $rd.ReadLine(); if (-not $first) { return }
        $hdr = @{}; while ($true) { $l = $rd.ReadLine(); if (-not $l) { break }; $i = $l.IndexOf(':'); if ($i -gt 0) { $hdr[$l.Substring(0, $i).Trim().ToLower()] = $l.Substring($i + 1).Trim() } }
        $parts = $first.Split(' '); $method = $parts[0]; $path = ($parts[1] -split '\?')[0]
        $origin = $hdr['origin']
        $cors = ''
        if ($origin -and ($Allowed -contains $origin)) { $cors = "Access-Control-Allow-Origin: $origin`r`nVary: Origin`r`nAccess-Control-Allow-Private-Network: true`r`nAccess-Control-Allow-Methods: GET, POST`r`nAccess-Control-Allow-Headers: Content-Type, X-EFP`r`n" }
        $req = $null; $len = 0; [void][int]::TryParse([string]$hdr['content-length'], [ref]$len)
        if ($method -eq 'POST' -and $len -gt 0 -and $len -lt 20000) { $buf = New-Object char[] $len; $got = 0; while ($got -lt $len) { $k = $rd.Read($buf, $got, $len - $got); if ($k -le 0) { break }; $got += $k }; try { $req = (-join $buf[0..($got - 1)]) | ConvertFrom-Json } catch {} }
        if ($origin -and -not $cors) { $code = '403 Forbidden'; $body = '{"ok":false,"why":"this page may not read EFP Link"}' }
        elseif ($method -eq 'OPTIONS') { $code = '204 No Content'; $body = '' }
        elseif ($method -eq 'POST') {
            # changes need a page we know (Origin) and our own header (which a plain form or link can't send)
            if (-not $origin -or $PilotFrom -notcontains $origin -or $hdr['x-efp'] -ne '1') { $code = '403 Forbidden'; $body = '{"ok":false,"why":"not allowed"}' }
            elseif ($path -eq '/refresh') { $script:wantRefresh = $true; $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/continue') { if ($script:dv -and $script:dv.wait) { $script:dv.cont = $true }; $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/mine') { $script:wantMine = $(if ($req) { $req } else { [pscustomobject]@{} }); $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/deliver') { $script:wantDeliver = $(if ($req) { $req } else { [pscustomobject]@{} }); $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/travel') { $script:wantTravel = $(if ($req) { $req } else { [pscustomobject]@{} }); $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/explore') { $script:wantExplore = $(if ($req) { $req } else { [pscustomobject]@{} }); $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/stop') { $script:wantStop = $true; $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/indplan') { $script:wantIndPlan = $(if ($req) { $req } else { [pscustomobject]@{ items = @() } }); $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/webspots') { $ws = @(); try { $ws = @(@($req.spots) | Where-Object { $_ -and $_.name -and @($_.m).Count -eq 3 } | Select-Object -First 200 | ForEach-Object { [pscustomobject]@{ name = ([string]$_.name).Substring(0, [math]::Min(80, ([string]$_.name).Length)); by = [string]$_.by; kind = [string]$_.kind; m = @($_.m | ForEach-Object { [double]$_ }) } }) } catch {}
                $script:webSpots = @{ sys = [string]$req.sys; list = $ws; at = Get-Date }; $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/backlogdone') { $u = $(if ($req) { [string]$req.upto }); if ($u -match '^\d+$') { Backlog-Done $u }; $code = '200 OK'; $body = '{"ok":true}' }
            elseif ($path -eq '/spotdel') { $sid = $(if ($req) { [string]$req.id }); if ($sid -and (Spot-Del $sid)) { $code = '200 OK'; $body = '{"ok":true}' } else { $code = '200 OK'; $body = '{"ok":false,"why":"no such spot"}' } }
            else { $code = '404 Not Found'; $body = '{"ok":false}' }
        }
        elseif ($method -ne 'GET') { $code = '405 Method Not Allowed'; $body = '{"ok":false}' }
        elseif ($path -eq '/stars') { $code = '200 OK'; $o = [ordered]@{ ok = $true }; $m = [ordered]@{}; foreach ($k in $script:stars.Keys) { if ($script:stars[$k]) { $m[$k] = $script:stars[$k] } }; $o.stars = $m; $body = ConvertTo-Json -InputObject $o -Compress -Depth 3 }
        elseif ($path -eq '/who') { $q = ''; try { $qs = ($parts[1] -split '\?', 2)[1]; foreach ($kv in ([string]$qs -split '&')) { if ($kv -like 'q=*') { $q = [uri]::UnescapeDataString($kv.Substring(2).Replace('+', ' ')) } } } catch {}
            $code = '200 OK'; $f = Fenris-Search $q 10; $body = ConvertTo-Json -Compress -Depth 4 -InputObject ([ordered]@{ ok = $f.ok; why = $f.why; characters = @($f.list) }) }
        elseif ($path -eq '/ping') { $script:webAt = Get-Date; $code = '200 OK'; $body = '{"ok":true,"link":' + $Version + ',"seq":' + $script:seq + ',"backlog":' + $script:blN + ',"stars":' + $script:starsN + ',"events":' + ($script:ev -ne $null) + '}'; $body = $body.Replace('True', 'true').Replace('False', 'false') }
        elseif ($path -eq '/state') { $script:webAt = Get-Date; $code = '200 OK'; $body = $script:json }
        elseif ($path -eq '/backlog') { $code = '200 OK'; $body = '{"ok":true,"items":[' + ((Backlog-Get) -join ',') + ']}' }
        elseif ($path -eq '/ship') { $code = '200 OK'; $d = $script:shipDump; if (-not $d -or ((Get-Date) - [datetime]::ParseExact($d.when, 'yyyy-MM-dd HH:mm:ss', $null)).TotalSeconds -gt 120) { $d = Ship-Dump }; $body = ConvertTo-Json -InputObject $d -Depth 12 -Compress }
        else { $code = '404 Not Found'; $body = '{"ok":false}' }
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
        $head = "HTTP/1.1 $code`r`nContent-Type: application/json; charset=utf-8`r`nCache-Control: no-store`r`n$($cors)Content-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n"
        $hb = [System.Text.Encoding]::ASCII.GetBytes($head); $s.Write($hb, 0, $hb.Length); if ($bytes.Length) { $s.Write($bytes, 0, $bytes.Length) }; $s.Flush()
    } catch {} finally { try { $client.Close() } catch {} }
}


# ---- which character: pairing is per character, so the helper reads one you name (remembered on this PC)
$cfgDir = Join-Path $env:LOCALAPPDATA 'EFP'; $cfgFile = Join-Path $cfgDir 'character.txt'
function Get-Char {
    $c = ''; if (Test-Path $cfgFile) { $c = ([string](Get-Content -LiteralPath $cfgFile -Raw)).Trim() }
    if ($c) { $a = Read-Host "Character: $c  (press Enter to keep, or type another character name to switch)"; if ($a -and $a.Trim()) { $c = $a.Trim() } }
    else { Say 'Which character should I read? Each character is paired once, the first time.' 'Yellow'; $c = ([string](Read-Host 'Your character name, exactly as in game')).Trim() }
    if ($c) { New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null; [System.IO.File]::WriteAllText($cfgFile, $c) }
    return $c
}
function Pair-Char($exe, $c) {
    Say ' '
    Say "Asking the game to pair '$Program' with $c, read-only (observe)..." 'Yellow'
    & $exe pair --character "$c" --program "$Program" --scopes observe
    Say ' '
    Say "Now switch to the game (logged in as $c): a window asks to allow this program." 'Yellow'
    Say "Check it says '$Program' and only 'observe', then click Allow." 'Yellow'
    Say '(It then shows under Settings > GHOST PROTOCOL > Paired programs.)' 'DarkGray'
    Read-Host 'Press Enter once you have clicked Allow' | Out-Null
}
function Ask-Pair($c) {
    Say ' '
    Say "The game didn't hand anything over for $c. Usually that means this character isn't paired yet" 'Yellow'
    Say "(a new character needs its own pairing), or it isn't the one logged in right now." 'Yellow'
    $a = Read-Host "Pair $c now? (Y/n)"
    return (-not $a -or $a.Trim() -match '^(y|yes)$')
}

function Serve-Pending { try { if ($listener.Server.IsBound) { while ($listener.Pending()) { Serve ($listener.AcceptTcpClient()) } } } catch {} }

# ---- go
$Host.UI.RawUI.WindowTitle = "EFP Link v$Build - leave open while you play"
Write-Host ''; Write-Host "EVE Frontier Planner - EFP Link (live) v$Build" -ForegroundColor Cyan
# this file's fingerprint: the website lists the real one under the download, so you can check your copy is genuine
try { if ($env:EFP_SELF -and (Test-Path -LiteralPath $env:EFP_SELF)) { Write-Host "SHA-256 of this copy: $((Get-FileHash -LiteralPath $env:EFP_SELF -Algorithm SHA256).Hash.ToLower())" -ForegroundColor DarkGray; Write-Host '(evefrontierplanner.com shows the real one under the download link: they should match)' -ForegroundColor DarkGray } } catch {}
Write-Host ''
$script:exe = Find-Gp
if (-not $script:exe) { Say "Couldn't find ghostprotocol.exe. It comes with the game, in the bin64 folder." 'Red'; Read-Host 'Press Enter to close' | Out-Null; exit 1 }
Say "Using $($script:exe)"
# Closing this window must close every Ghost Protocol companion it started, at once. Otherwise a companion keeps
# running on its own, holds the game's connection, and the game can refuse the next log-on until the PC restarts.
# Windows does this for us: this window joins a "job" set to end all its members when the window goes away.
try {
    Add-Type -Namespace EFP -Name Job -ErrorAction Stop -MemberDefinition @'
[DllImport("kernel32.dll", CharSet=CharSet.Unicode)] public static extern System.IntPtr CreateJobObject(System.IntPtr a, string n);
[DllImport("kernel32.dll")] public static extern bool SetInformationJobObject(System.IntPtr j, int c, System.IntPtr i, uint l);
[DllImport("kernel32.dll")] public static extern bool AssignProcessToJobObject(System.IntPtr j, System.IntPtr p);
[DllImport("kernel32.dll")] public static extern System.IntPtr GetCurrentProcess();
public static bool KillOnClose() {
    System.IntPtr j = CreateJobObject(System.IntPtr.Zero, null); if (j == System.IntPtr.Zero) return false;
    int size = System.IntPtr.Size == 8 ? 144 : 112;          // JOBOBJECT_EXTENDED_LIMIT_INFORMATION
    System.IntPtr b = System.Runtime.InteropServices.Marshal.AllocHGlobal(size);
    for (int i = 0; i < size; i++) System.Runtime.InteropServices.Marshal.WriteByte(b, i, 0);
    System.Runtime.InteropServices.Marshal.WriteInt32(b, 16, 0x2000);   // LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    bool ok = SetInformationJobObject(j, 9, b, (uint)size) && AssignProcessToJobObject(j, GetCurrentProcess());
    System.Runtime.InteropServices.Marshal.FreeHGlobal(b); return ok;   // the job's handle stays open until this window closes
}
'@
    if (-not [EFP.Job]::KillOnClose()) { Say "(Couldn't tie the companions to this window: if the game won't log on after closing it, run EFP Link again and it will tidy up.)" 'DarkGray' }
} catch {}
# companions left running by an earlier EFP Link that was closed (theirs is gone): close them now
try {
    $alive = @{}; Get-Process | ForEach-Object { $alive[$_.Id] = $true }
    $old = @(Get-CimInstance Win32_Process -Filter "Name='ghostprotocol.exe'" -ErrorAction Stop | Where-Object { $_.CommandLine -match 'EFP Planner' -and -not $alive[[int]$_.ParentProcessId] })
    if ($old.Count) { $old | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; Say "Closed $($old.Count) Ghost Protocol companion$(if ($old.Count -gt 1) { 's' }) left running by an earlier EFP Link." 'Yellow'; Start-Sleep -Seconds 1 }
} catch {}
$script:char = Get-Char
if (-not $script:char) { Read-Host 'Press Enter to close' | Out-Null; exit 1 }
# the port: if something left over holds it (an old EFP Link, or a companion it started), offer to close that
function Port-Owner { try { $c = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction Stop | Select-Object -First 1; if ($c) { return Get-Process -Id $c.OwningProcess -ErrorAction Stop } } catch {}; return $null }
function Open-Port {
    for ($try = 0; $try -lt 3; $try++) {
        try { $listener.Start(); break } catch {}
        $p = Port-Owner
        if ($p -and $p.Id -ne $PID -and $p.ProcessName -match '^(ghostprotocol|powershell|pwsh)$') {
            Say "Port $Port is held by $($p.ProcessName) (process $($p.Id)), most likely left over from an earlier EFP Link." 'Yellow'
            $a = Read-Host 'Close it and carry on? [Y/n]'
            if ($a -and $a.Trim() -notmatch '^(y|yes)$') { break }
            if ($p.ProcessName -match 'powershell|pwsh') { Get-CimInstance Win32_Process -Filter "ParentProcessId=$($p.Id)" -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } }
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1
        } else { Start-Sleep -Seconds 1 }
    }
    if (-not $listener.Server.IsBound) {
        $p = Port-Owner; $who = if ($p) { " by $($p.ProcessName) (process $($p.Id))" } else { '' }
        Say "Port $Port is in use$who. If EFP Link is open in another window, use that one; otherwise restart the PC." 'Red'; Read-Host 'Press Enter to close' | Out-Null; exit 1
    }
    # the companions started later must not inherit the port (or closing this window leaves it taken)
    try { Add-Type -Namespace EFP -Name Win -MemberDefinition '[DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetHandleInformation(System.IntPtr h, uint mask, uint flags);' -ErrorAction Stop } catch {}
    try { [void][EFP.Win]::SetHandleInformation($listener.Server.Handle, 1, 0) } catch {}
}
Open-Port

# the first read: if the companion won't start (game not running, not logged in as this character, a pairing
# left unanswered...), say so and offer to pair or try again, instead of closing
while ($true) {
    try { Refresh -All; break } catch {
        $msg = "$_"; Stop-Mcp
        if ($msg -match 'not_paired') {
            # the usual case: this program isn't paired with this character yet (or the pairing was skipped)
            Say "'$Program' isn't paired with $($script:char) yet." 'Yellow'
            $a = Read-Host "[Enter] pair it now (read-only), [Q] quit"
            if ($a -match '^\s*q') { exit 0 }
            Pair-Char $script:exe $script:char; continue
        }
        Say $msg 'Red'
        Say "Check: the game is running, you're logged in as $($script:char) and in space, and no Ghost Protocol window is waiting in the game." 'Yellow'
        $a = Read-Host "[P] pair $($script:char) now, [Enter] try again, [Q] quit"
        if ($a -match '^\s*q') { exit 0 }
        if ($a -match '^\s*p') { Stop-Mcp; Pair-Char $script:exe $script:char }
        Stop-Mcp
    }
}

if (-not $script:reads['list_cargo'].ok) {
    if (Ask-Pair $script:char) { Pair-Char $script:exe $script:char; Stop-Mcp; Start-Mcp; Refresh -All }
    if (-not $script:reads['list_cargo'].ok) { Say "Still nothing from the game for $($script:char) (logged in, in your ship?). I'll keep trying every minute." 'Yellow' }
}
Start-Events
# ---- the EFP Link panel: one small window that stays over the game (borderless/windowed), replacing the console
# Tabs: Status (what's running, Continue/Stop, log), Mining, Scan, Travel and PvP (read-only watch). Hotkeys:
#   Ctrl+Shift+O show / hide    Ctrl+Shift+L let clicks pass through to the game    Ctrl+Shift+I more / less see-through
$script:panel = $null; $script:pseq = -1; $script:quit = $false; $script:plog = New-Object System.Collections.ArrayList
$script:lastMine = $null; $script:lastTravel = $null; $script:pvpWarned = @{}
function Panel-Dist($m) { $m = [double]$m; if ($m -ge 1.496e10) { '{0:N1} AU' -f ($m / 1.496e11) } elseif ($m -ge 1e4) { '{0:N0} km' -f ($m / 1000) } else { '{0:N0} m' -f $m } }
function Panel-Start {
    try {
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        try { [System.Windows.Forms.Application]::EnableVisualStyles() } catch {}
        Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class EfpTabHost : Panel {
    public System.Collections.Generic.List<Control> TabPages = new System.Collections.Generic.List<Control>();
    Control sel;
    public event EventHandler SelectedIndexChanged;
    public Control SelectedTab { get { return sel; } set { if (value == null) return; foreach (Control p in TabPages) p.Visible = (p == value); sel = value; if (SelectedIndexChanged != null) SelectedIndexChanged(this, EventArgs.Empty); } }
    public int SelectedIndex { get { return TabPages.IndexOf(sel); } set { if (value >= 0 && value < TabPages.Count) SelectedTab = TabPages[value]; } }
    public void AddPage(Control p) { p.Size = ClientSize; p.Visible = false; TabPages.Add(p); Controls.Add(p); p.Dock = DockStyle.Fill; }
}
public class EfpPanelForm : Form {
    public static int Last = 0;
    [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool FlashWindow(IntPtr h, bool invert);
    [DllImport("user32.dll")] public static extern bool SetLayeredWindowAttributes(IntPtr h, uint key, byte alpha, uint flags);
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
    protected override void WndProc(ref Message m) { if (m.Msg == 0x0312) Last = m.WParam.ToInt32(); base.WndProc(ref m); }
    // a layered window (0x80000) is drawn fully transparent until it's told how opaque it is: always say so, or the panel
    // comes back from Hide invisible and lets every click through
    public void Through(bool on) { int ex = GetWindowLong(Handle, -20) | 0x80000; if (on) ex |= 0x20; else ex &= ~0x20; SetWindowLong(Handle, -20, ex); SetLayeredWindowAttributes(Handle, 0, (byte)Math.Round(Math.Max(0.2, Math.Min(1.0, Opacity)) * 255), 2); }
    public void Dark() { int on = 1; try { if (DwmSetWindowAttribute(Handle, 20, ref on, 4) != 0) DwmSetWindowAttribute(Handle, 19, ref on, 4); } catch { } }
    public void Flash() { FlashWindow(Handle, true); }
}
'@ -ErrorAction SilentlyContinue
        $C = { param($h) [System.Drawing.ColorTranslator]::FromHtml($h) }
        $FNT = { param($sz, $bold) New-Object System.Drawing.Font('Segoe UI', $sz, $(if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular })) }
        $BG = & $C '#0b1016'; $CARD = & $C '#121a22'; $TXT = & $C '#dfe7ef'; $MUT = & $C '#8696a7'
        $f = New-Object EfpPanelForm
        $f.Text = "EFP Link v$Build"; $f.Icon = (Efp-IconObj 32); $f.TopMost = $true; $f.FormBorderStyle = 'SizableToolWindow'; $f.BackColor = $BG; $f.ForeColor = $TXT
        $f.ClientSize = New-Object System.Drawing.Size(380, 524); $f.MinimumSize = New-Object System.Drawing.Size(320, 400)
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea; $f.StartPosition = 'Manual'; $f.Location = New-Object System.Drawing.Point(($wa.Right - 380), ($wa.Top + 80))
        $P = @{}
        # header (all tabs)
        $mkLab = { param($par, $x, $y, $w, $h, $sz, $bold, $col, $anchor)
            $l = New-Object System.Windows.Forms.Label; $l.Location = New-Object System.Drawing.Point($x, $y); $l.Size = New-Object System.Drawing.Size($w, $h)
            $l.Anchor = $anchor; $l.Font = & $FNT $sz $bold; $l.ForeColor = & $C $col; $l.AutoEllipsis = $true; $par.Controls.Add($l); $l }
        $mkBtn = { param($par, $x, $y, $w, $t, $bg, $anchor)
            $b = New-Object System.Windows.Forms.Button; $b.Location = New-Object System.Drawing.Point($x, $y); $b.Size = New-Object System.Drawing.Size($w, 28); $b.Text = $t
            $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = & $C '#2a3a4a'; $b.BackColor = & $C $bg; $b.ForeColor = $TXT; $b.Font = & $FNT 9 $true; $b.Anchor = $anchor; $par.Controls.Add($b); $b }
        $mkBox = { param($par, $x, $y, $w, $h, $anchor)
            $t = New-Object System.Windows.Forms.TextBox; $t.Multiline = $true; $t.ReadOnly = $true; $t.WordWrap = $true; $t.ScrollBars = 'Vertical'
            $t.Location = New-Object System.Drawing.Point($x, $y); $t.Size = New-Object System.Drawing.Size($w, $h); $t.Anchor = $anchor
            $t.BackColor = $CARD; $t.ForeColor = & $C '#c2ccd6'; $t.BorderStyle = 'None'; $t.Font = & $FNT 8.75 $false; $t.TabStop = $false; $t.HideSelection = $true
            $t.add_GotFocus({ param($s) $s.SelectionStart = 0; $s.SelectionLength = 0 }); $t.add_TextChanged({ param($s) $s.SelectionStart = 0; $s.SelectionLength = 0 }); $par.Controls.Add($t); $t }
        $TL = 'Top,Left,Right'; $ALL = 'Top,Bottom,Left,Right'
        $P.who = & $mkLab $f 10 6 200 20 10 $true '#dfe7ef' $TL
        $P.where = & $mkLab $f 10 26 200 18 9 $false '#8696a7' $TL
        $P.flee = New-Object System.Windows.Forms.Button; $P.flee.Location = New-Object System.Drawing.Point(216, 10); $P.flee.Size = New-Object System.Drawing.Size(76, 28); $P.flee.Text = 'FLEE'; $P.flee.FlatStyle = 'Flat'
        $P.flee.FlatAppearance.BorderColor = & $C '#a03a32'; $P.flee.BackColor = & $C '#5a1d1a'; $P.flee.ForeColor = & $C '#ffd9d4'; $P.flee.Font = & $FNT 9 $true; $P.flee.Anchor = 'Top,Right'; $P.flee.TabStop = $false; $f.Controls.Add($P.flee)
        $P.flee.add_Click({ $script:wantFlee = $true })
        $P.upd = New-Object System.Windows.Forms.Button; $P.upd.Location = New-Object System.Drawing.Point(10, 25); $P.upd.Size = New-Object System.Drawing.Size(200, 21); $P.upd.FlatStyle = 'Flat'; $P.upd.Visible = $false; $P.upd.TabStop = $false
        $P.upd.FlatAppearance.BorderColor = & $C '#3f8a55'; $P.upd.BackColor = & $C '#173a2a'; $P.upd.ForeColor = & $C '#c9f5d4'; $P.upd.Font = & $FNT 8.5 $true; $f.Controls.Add($P.upd); $P.upd.BringToFront()
        $P.upd.add_Click({ $script:wantUpd = $true })
        $P.pairAll = New-Object System.Windows.Forms.Button; $P.pairAll.Location = New-Object System.Drawing.Point(296, 10); $P.pairAll.Size = New-Object System.Drawing.Size(76, 28); $P.pairAll.Text = 'Pair all'; $P.pairAll.FlatStyle = 'Flat'
        $P.pairAll.FlatAppearance.BorderColor = & $C '#3a5a7a'; $P.pairAll.BackColor = & $C '#18324a'; $P.pairAll.ForeColor = & $C '#dfe7ef'; $P.pairAll.Font = & $FNT 8.5 $true; $P.pairAll.Anchor = 'Top,Right'; $P.pairAll.TabStop = $false; $f.Controls.Add($P.pairAll)
        $P.pairAll.add_Click({ Pair-All })
        $tabs = New-Object EfpTabHost; $tabs.Location = New-Object System.Drawing.Point(6, 106); $tabs.Size = New-Object System.Drawing.Size(368, 384); $tabs.Anchor = $ALL; $tabs.BackColor = $BG   # the tab names are the strip of buttons above
        $tabs.Font = & $FNT 8.75 $false; $f.Controls.Add($tabs); $P.tabs = $tabs
        $mkTab = { param($name) $tp = New-Object System.Windows.Forms.Panel; $tp.Text = $name; $tp.BackColor = $BG; $tp.ForeColor = $TXT; $tp.AutoScroll = $true; $tp.AutoScrollMargin = New-Object System.Drawing.Size(0, 10); $tabs.AddPage($tp); $tp }   # a scroll bar shows when a tab holds more than fits
        # -- Status
        $t1 = & $mkTab 'Status'
        $P.job = & $mkLab $t1 6 6 280 20 9.5 $true '#9fd3ff' $TL
        $P.ver = & $mkLab $t1 286 8 50 16 7.5 $false '#6f8090' 'Top,Right'; $P.ver.Text = "v$Build"; $P.ver.TextAlign = 'TopRight'
        $P.state = & $mkLab $t1 6 26 330 18 9 $true '#dfe7ef' $TL
        $P.bar = New-Object System.Windows.Forms.ProgressBar; $P.bar.Location = New-Object System.Drawing.Point(6, 48); $P.bar.Size = New-Object System.Drawing.Size(328, 10); $P.bar.Anchor = $TL; $P.bar.Style = 'Continuous'; $t1.Controls.Add($P.bar)
        $P.msg = & $mkBox $t1 6 62 328 44 $TL; $P.msg.ScrollBars = 'None'; $P.msg.BackColor = $BG
        $P.cont = & $mkBtn $t1 6 110 106 '> Continue' '#173a2a' 'Top,Left'
        $P.stop = & $mkBtn $t1 116 110 106 'Stop' '#3a1b19' 'Top,Left'
        $P.plan = & $mkBtn $t1 226 110 108 'Planner' '#18232e' 'Top,Left'
        $P.sIgn = New-Object System.Windows.Forms.CheckBox; $P.sIgn.Text = 'Keep going when another ship comes within 5 km'; $P.sIgn.Location = New-Object System.Drawing.Point(6, 142); $P.sIgn.Size = New-Object System.Drawing.Size(328, 22); $P.sIgn.Anchor = $TL; $P.sIgn.ForeColor = $TXT; $P.sIgn.Checked = [bool](Set-Get 'ignoreShips' $false); $t1.Controls.Add($P.sIgn)
        $P.sIgn.add_CheckedChanged({ $on = $script:panel.Tag.sIgn.Checked; Set-Put 'ignoreShips' $on; Say $(if ($on) { 'Casts and trips keep going when another ship is near (damage still stops them)' } else { 'Casts and trips stop when another ship comes within 5 km' }) 'Cyan' })
        $P.log = & $mkBox $t1 6 166 328 192 $ALL
        $mkLV = { param($par, $y, $h, $cols)
            $v = New-Object System.Windows.Forms.ListView; $v.View = 'Details'; $v.FullRowSelect = $true; $v.HideSelection = $false; $v.MultiSelect = $false
            $v.Location = New-Object System.Drawing.Point(6, $y); $v.Size = New-Object System.Drawing.Size(328, $h); $v.Anchor = $ALL; $v.BackColor = $CARD; $v.ForeColor = $TXT; $v.BorderStyle = 'None'; $v.Font = & $FNT 8.5 $false
            foreach ($c in $cols) { [void]$v.Columns.Add($c[0], $c[1]) }; $par.Controls.Add($v); $v }
        # -- Mining
        $t2 = & $mkTab 'Mining'
        $P.mInfo = & $mkBox $t2 6 6 328 58 $TL; $P.mInfo.BackColor = $BG
        # rocks near your ship: the overview's name and heading, analysed ores when you've scanned one; Approach flies alongside
        $P.mRocks = & $mkLV $t2 68 90 @(@('Rock', 120), @('Type', 70), @('Distance', 66), @('Heading', 66)); $P.mRocks.Anchor = 'Top,Left,Right'   # its height is set in Settings (List height): what sits below moves down with it
        $P.mRockF = & $mkBtn $t2 6 162 96 'Find rocks' '#18232e' 'Top,Left'; $P.mRockA = & $mkBtn $t2 106 162 96 'Approach' '#173a2a' 'Top,Left'; $P.mRockU = & $mkBtn $t2 206 162 128 'Mine this one' '#18232e' 'Top,Left'
        $P.mRockF.add_Click({ $script:wantRocks = $true })
        $P.mRockA.add_Click({ $o = Rock-Sel; if ($o) { $script:wantAppr = $o } else { Say 'Press Find rocks, then pick one' 'Yellow' } })
        $P.mRockU.add_Click({ Rock-Use })
        Mark-Menu $P.mRocks { Rock-Sel }
        $P.mRocks.add_SelectedIndexChanged({ if ($script:panel.Tag.mRocks.SelectedItems.Count) { $script:wantRockWhere = $true } })
        $P.mAgain = & $mkBtn $t2 6 196 160 'Mine again (last site)' '#173a2a' 'Top,Left'
        $P.mStop = & $mkBtn $t2 172 196 80 'Stop' '#3a1b19' 'Top,Left'
        $P.mMap = & $mkBtn $t2 256 196 78 'Map' '#18232e' 'Top,Left'
        $P.mScoop = New-Object System.Windows.Forms.CheckBox; $P.mScoop.Text = 'Auto-scoop: reel in ore your lasers drop (within 2.5 km)'; $P.mScoop.Location = New-Object System.Drawing.Point(6, 228); $P.mScoop.Size = New-Object System.Drawing.Size(328, 22); $P.mScoop.Anchor = $TL; $P.mScoop.ForeColor = $TXT; $t2.Controls.Add($P.mScoop)
        $P.mScoop.add_CheckedChanged({ Scoop-Set 'mine' $script:panel.Tag.mScoop.Checked })
        $P.mHelp = & $mkLab $t2 6 252 328 34 8.5 $false '#8696a7' $TL
        $P.mHelp.Text = '"Mine again" repeats your last run (same site, hub and trips). For a new run, pick a belt, rock or rift and a hub on the map.'
        # dock at an assembly nearby (yours, or one that lets you dock)
        $P.mDockL = & $mkLab $t2 6 288 328 16 8.5 $true '#9fd3ff' $TL; $P.mDockL.Text = 'Dock at an assembly nearby'
        $P.mDockC = New-Object System.Windows.Forms.ComboBox; $P.mDockC.DropDownStyle = 'DropDownList'; $P.mDockC.Location = New-Object System.Drawing.Point(6, 308); $P.mDockC.Size = New-Object System.Drawing.Size(328, 22); $P.mDockC.Anchor = $TL; $P.mDockC.BackColor = $CARD; $P.mDockC.ForeColor = $TXT; $P.mDockC.FlatStyle = 'Flat'; $t2.Controls.Add($P.mDockC)
        $P.mDock = & $mkBtn $t2 6 336 106 'Dock' '#173a2a' 'Top,Left'
        $P.mUndock = & $mkBtn $t2 116 336 90 'Undock' '#18232e' 'Top,Left'
        $P.mDockR = & $mkBtn $t2 210 336 124 'Find assemblies' '#18232e' 'Top,Left'
        $P.mDockR.add_Click({ Dock-List })
        $P.mDock.add_Click({ $c = $script:panel.Tag.mDockC; $l = @($script:dockList); if ($c.SelectedIndex -lt 0 -or $c.SelectedIndex -ge $l.Count) { Say 'Press Find assemblies, then pick one' 'Yellow'; return }; $o = $l[$c.SelectedIndex]; Go-Start 'dock' ([string]$o.ball_id) ([string]$(if ($o.name) { $o.name } else { $o.type_name })) })
        $P.mUndock.add_Click({ Go-Start 'undock' '' '' })
        # auto-mine from here: the spot, a rock (or the nearest), the hub, trips, flee
        $P.amL = & $mkLab $t2 6 372 328 16 8.5 $true '#9fd3ff' $TL; $P.amL.Text = 'Auto-mine (spot and hub in the same system)'
        $P.amHubB = & $mkBtn $t2 6 392 106 'Set hub' '#18232e' 'Top,Left'; $P.amSpotB = & $mkBtn $t2 116 392 130 'Mark this spot' '#18232e' 'Top,Left'; $P.amRockB = & $mkBtn $t2 250 392 84 'Rocks' '#18232e' 'Top,Left'
        $P.amRock = New-Object System.Windows.Forms.ComboBox; $P.amRock.DropDownStyle = 'DropDownList'; $P.amRock.Location = New-Object System.Drawing.Point(6, 424); $P.amRock.Size = New-Object System.Drawing.Size(328, 22); $P.amRock.Anchor = $TL; $P.amRock.BackColor = $CARD; $P.amRock.ForeColor = $TXT; $P.amRock.FlatStyle = 'Flat'; $P.amRock.TabStop = $false; [void]$P.amRock.Items.Add('Nearest asteroid (auto)'); $P.amRock.SelectedIndex = 0; $t2.Controls.Add($P.amRock)
        $P.amLoops = New-Object System.Windows.Forms.NumericUpDown; $P.amLoops.Location = New-Object System.Drawing.Point(6, 454); $P.amLoops.Size = New-Object System.Drawing.Size(52, 22); $P.amLoops.Minimum = 1; $P.amLoops.Maximum = 99; $P.amLoops.Value = 5; $P.amLoops.Anchor = $TL; $t2.Controls.Add($P.amLoops)
        $null = & $mkLab $t2 62 457 40 18 8.5 $false '#8696a7' $TL; $t2.Controls[$t2.Controls.Count - 1].Text = 'trips'
        $P.amFlee = New-Object System.Windows.Forms.CheckBox; $P.amFlee.Text = 'Flee if attacked'; $P.amFlee.Location = New-Object System.Drawing.Point(104, 454); $P.amFlee.Size = New-Object System.Drawing.Size(130, 22); $P.amFlee.Anchor = $TL; $P.amFlee.ForeColor = $TXT; $P.amFlee.Checked = $true; $t2.Controls.Add($P.amFlee)
        $P.amGo = & $mkBtn $t2 238 452 96 'Start' '#173a2a' 'Top,Left'
        $P.amFleeTo = New-Object System.Windows.Forms.ComboBox; $P.amFleeTo.DropDownStyle = 'DropDownList'; $P.amFleeTo.Location = New-Object System.Drawing.Point(6, 482); $P.amFleeTo.Size = New-Object System.Drawing.Size(328, 22); $P.amFleeTo.Anchor = $TL; $P.amFleeTo.BackColor = $CARD; $P.amFleeTo.ForeColor = $TXT; $P.amFleeTo.FlatStyle = 'Flat'; $P.amFleeTo.TabStop = $false
        [void]$P.amFleeTo.Items.Add('Flee to: the hub (cast there and dock)'); [void]$P.amFleeTo.Items.Add('Flee to: open space 3 light seconds away (a clear line)'); $P.amFleeTo.SelectedIndex = 0; $t2.Controls.Add($P.amFleeTo)
        $P.amInfo = & $mkLab $t2 6 510 328 46 8.5 $false '#8696a7' $TL; $P.amInfo.Text = 'Set hub: your assembly here (from Find assemblies). Mark this spot: at the rocks. It mines until the hold is full, casts to the hub, docks, puts the ore in its storage (your wallet signs), casts back, repeats. Flee if attacked: casts at once to the hub and docks, or to open space 3 light seconds away along a line nothing blocks, then stops.'
        $P.amHubB.add_Click({ $c = $script:panel.Tag.mDockC; $l = @($script:dockList); if ($c.SelectedIndex -lt 0 -or $c.SelectedIndex -ge $l.Count) { Say 'Press Find assemblies, then pick your hub' 'Yellow'; return }; $o = $l[$c.SelectedIndex]
            $pos = $null; try { $pos = @($o.position | ForEach-Object { [double]$_ }) } catch {}
            if (-not $pos -or $pos.Count -ne 3) { $ss = Read-One 'get_ship_state' @{}; try { $pos = @($ss.data[0].position | ForEach-Object { [double]$_ }) } catch {}; Say 'The game gave no position for the hub: using where your ship is now (set the hub while next to it)' 'Yellow' }
            $nm = if ($o.name) { [string]$o.name } else { [string]$o.type_name }; $script:amHub = [ordered]@{ name = $nm; ball = [string]$o.ball_id; m = $pos; sys = (Sys-Now) }; [void](Spot-Add 'hub' $nm $script:amHub.sys $pos ([string]$o.ball_id)); Say "Hub: $nm in $($script:amHub.sys)" 'Green'; $script:panel.Tag.amHubB.Text = 'Hub set' })
        $P.amSpotB.add_Click({ $ss = Read-One 'get_ship_state' @{}; $pos = $null; try { $pos = @($ss.data[0].position | ForEach-Object { [double]$_ }) } catch {}
            if (-not $pos -or $pos.Count -ne 3) { Say "Couldn't read your ship's position" 'Yellow'; return }
            $sy = Sys-Now; $script:amSpot = [ordered]@{ m = $pos; name = "mining spot in $sy"; sys = $sy }; [void](Spot-Add 'mining' "Mining spot $((Get-Date).ToString('MMM d HH:mm'))" $sy $pos ''); Say "Mining spot marked in $sy" 'Green'; $script:panel.Tag.amSpotB.Text = 'Spot marked' })
        $P.amRockB.add_Click({ $objs = Near-Objects; $script:amRocks = @($objs | Where-Object { $_ -and ([string]$_.group_name -match 'Asteroid' -or [string]$_.category_name -match 'Asteroid') } | Sort-Object { [double]$_.distance } | Select-Object -First 25)
            $c = $script:panel.Tag.amRock; $c.Items.Clear(); [void]$c.Items.Add('Nearest asteroid (auto)'); foreach ($o in $script:amRocks) { [void]$c.Items.Add("$(if ($o.name) { $o.name } else { $o.type_name }) - $(Panel-Dist $o.distance)") }; $c.SelectedIndex = 0; Say "Rocks nearby: $($script:amRocks.Count)" 'DarkGray' })
        $P.amGo.add_Click({ Mine-FromPanel })
        # -- Scan
        $t3 = & $mkTab 'Scan'
        $P.sInfo = & $mkBox $t3 6 6 328 310 $ALL
        $P.sRead = & $mkBtn $t3 6 322 110 'Read now' '#18232e' 'Bottom,Left'
        $P.sMap = & $mkBtn $t3 120 322 110 'Open the map' '#18232e' 'Bottom,Left'
        # -- System: the places in this system a cast can take you
        $t4 = & $mkTab 'System'
        $P.yInfo = & $mkLab $t4 6 4 328 34 8.5 $false '#c7d2dc' $TL
        $P.yList = New-Object System.Windows.Forms.TreeView; $P.yList.Location = New-Object System.Drawing.Point(6, 40); $P.yList.Size = New-Object System.Drawing.Size(356, 190); $P.yList.Anchor = $ALL
        $P.yList.BackColor = $CARD; $P.yList.ForeColor = $TXT; $P.yList.BorderStyle = 'None'; $P.yList.Font = & $FNT 8.75 $false; $P.yList.HideSelection = $false; $P.yList.FullRowSelect = $true; $P.yList.ShowLines = $false; $t4.Controls.Add($P.yList)
        $P.ySave = & $mkBtn $t4 6 232 106 'Save spot here' '#18324a' 'Bottom,Left'; $P.yRen = & $mkBtn $t4 116 232 70 'Rename' '#18232e' 'Bottom,Left'
        $P.yDel = & $mkBtn $t4 190 232 70 'Delete' '#3a1b19' 'Bottom,Left'; $P.yFlt = & $mkBtn $t4 264 232 70 'Share...' '#18232e' 'Bottom,Left'
        $P.ySave.add_Click({ Spot-SaveHere }); $P.yRen.add_Click({ Spot-Act 'rename' }); $P.yDel.add_Click({ Spot-Act 'delete' }); $P.yFlt.add_Click({ param($s2) $cm = New-Object System.Windows.Forms.ContextMenuStrip; $cm.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1b2530'); $cm.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#dfe7ef')
            foreach ($e in @(@('Share with my tribe (their EFP Link and map)', 'share'), @('Stop sharing with my tribe', 'unshare'), @('Fleet broadcast: warp to (a hub)', 'fleet'))) { $mi = New-Object System.Windows.Forms.ToolStripMenuItem($e[0]); $mi.Tag = $e[1]; $mi.add_Click({ param($s3) Spot-Act ([string]$s3.Tag) }); [void]$cm.Items.Add($mi) }
            $cm.Show($s2, (New-Object System.Drawing.Point(0, $s2.Height))) })
        $P.yCast = & $mkBtn $t4 6 262 106 'Cast there' '#173a2a' 'Bottom,Left'
        $P.yStop = & $mkBtn $t4 116 262 70 'Stop' '#3a1b19' 'Bottom,Left'
        $P.yRef = & $mkBtn $t4 190 262 70 'Refresh' '#18232e' 'Bottom,Left'
        $P.yWeb = & $mkBtn $t4 264 262 70 'To Map' '#18232e' 'Bottom,Left'
        $P.yEvade = New-Object System.Windows.Forms.CheckBox; $P.yEvade.Location = New-Object System.Drawing.Point(6, 296); $P.yEvade.Size = New-Object System.Drawing.Size(120, 22); $P.yEvade.Text = 'Evade Locus'; $P.yEvade.Anchor = 'Bottom,Left'; $P.yEvade.ForeColor = $TXT; $P.yEvade.Font = & $FNT 8.75 $true; $t4.Controls.Add($P.yEvade)
        $P.yEvA = New-Object System.Windows.Forms.ComboBox; $P.yEvA.DropDownStyle = 'DropDownList'; $P.yEvA.Location = New-Object System.Drawing.Point(130, 296); $P.yEvA.Size = New-Object System.Drawing.Size(204, 22); $P.yEvA.Anchor = 'Bottom,Left'; $P.yEvA.BackColor = $CARD; $P.yEvA.ForeColor = $TXT; $P.yEvA.FlatStyle = 'Flat'
        [void]$P.yEvA.Items.AddRange(@('Come in from the side (90 deg)', 'Come in at a slant (60 deg)', 'Come in from far round (135 deg)')); $P.yEvA.SelectedIndex = 0; $t4.Controls.Add($P.yEvA)
        $P.yShort = New-Object System.Windows.Forms.CheckBox; $P.yShort.Location = New-Object System.Drawing.Point(6, 322); $P.yShort.Size = New-Object System.Drawing.Size(150, 22); $P.yShort.Text = 'Stop short by'; $P.yShort.Anchor = 'Bottom,Left'; $P.yShort.ForeColor = $TXT; $P.yShort.Font = & $FNT 8.75 $true; $t4.Controls.Add($P.yShort)
        $P.yShortN = New-Object System.Windows.Forms.NumericUpDown; $P.yShortN.Location = New-Object System.Drawing.Point(160, 322); $P.yShortN.Size = New-Object System.Drawing.Size(80, 22); $P.yShortN.Minimum = 1; $P.yShortN.Maximum = 100000; $P.yShortN.Increment = 10; $P.yShortN.Value = 100; $P.yShortN.Anchor = 'Bottom,Left'; $P.yShortN.BackColor = $CARD; $P.yShortN.ForeColor = $TXT; $t4.Controls.Add($P.yShortN)
        [void](& $mkLab $t4 246 325 40 20 8.75 $true '#c7d2dc' 'Bottom,Left'); $t4.Controls[$t4.Controls.Count - 1].Text = 'km'
        $P.yHelp = & $mkLab $t4 6 350 328 40 8 $false '#8696a7' 'Bottom,Left,Right'
        $P.yHelp.Text = 'Your spots (hubs, mining spots, saved spots) are listed first: Delete or Rename the one picked. Cast flies there and stops on arrival. Stop short lands that many km before the place, on the line to it. Evade Locus casts to a side point first, then in from that angle (dodging Locus traps on the straight line).'
        $P.yList.add_NodeMouseDoubleClick({ param($s, $e) if ($e.Node.Tag) { Sys-Cast } })
        $P.yCast.add_Click({ Sys-Cast }); $P.yStop.add_Click({ $script:wantStop = $true }); $P.yRef.add_Click({ Sys-Load })
        $P.yWeb.add_Click({ $sn = [string]$script:sysKey; if ($sn) { Start-Process ('https://evefrontierplanner.com/map.html#sys=' + [uri]::EscapeDataString($sn)) } else { Start-Process 'https://evefrontierplanner.com/map.html#map' } })
        # -- Map: other systems; travel by stargate
        $t7 = & $mkTab 'Map'
        $P.aFind = New-Object System.Windows.Forms.TextBox; $P.aFind.Location = New-Object System.Drawing.Point(6, 6); $P.aFind.Size = New-Object System.Drawing.Size(236, 22); $P.aFind.Anchor = $TL; $P.aFind.BackColor = $CARD; $P.aFind.ForeColor = $TXT; $P.aFind.BorderStyle = 'FixedSingle'; $t7.Controls.Add($P.aFind)
        $P.aGo = & $mkBtn $t7 246 4 88 'Find' '#18232e' 'Top,Right'
        $P.aList = & $mkLV $t7 36 206 @(@('System', 120), @('Jumps', 48), @('ly', 56), @('Via', 96))
        $P.aHow = New-Object System.Windows.Forms.ComboBox; $P.aHow.DropDownStyle = 'DropDownList'; $P.aHow.Location = New-Object System.Drawing.Point(6, 247); $P.aHow.Size = New-Object System.Drawing.Size(328, 24); $P.aHow.Anchor = 'Bottom,Left,Right'; $P.aHow.BackColor = $CARD; $P.aHow.ForeColor = $TXT; $P.aHow.FlatStyle = 'Flat'; $P.aHow.TabStop = $false
        [void]$P.aHow.Items.Add('Through stargates (cast to each gate and jump)'); [void]$P.aHow.Items.Add('Straight line (not working yet: shows the stars only)'); $P.aHow.SelectedIndex = 0; $t7.Controls.Add($P.aHow)
        $P.aHow.add_SelectedIndexChanged({ if (-not $script:mapQ) { Map-Load '' } })   # Nearby follows the choice: stargate neighbours, or the nearest stars
        $P.aTravel = & $mkBtn $t7 6 276 106 'Travel there' '#173a2a' 'Bottom,Left'
        $P.aNear = & $mkBtn $t7 116 276 70 'Nearby' '#18232e' 'Bottom,Left'
        $P.aStop = & $mkBtn $t7 190 276 70 'Stop' '#3a1b19' 'Bottom,Left'
        $P.aWeb = & $mkBtn $t7 264 276 70 'To Map' '#18232e' 'Bottom,Left'
        $P.aHelp = & $mkLab $t7 6 308 328 50 8 $false '#8696a7' 'Bottom,Left,Right'
        $P.aHelp.Text = 'Stargates: systems within 3 jumps; Travel there casts to each gate and jumps. Straight line: lists the 25 nearest known stars, but travel there is NOT working yet: the game does not let programs add Cast Torches to a cast. Cast to those stars yourself in the game for now.'
        $P.aGo.add_Click({ Map-Load ([string]$script:panel.Tag.aFind.Text) })
        $P.aFind.add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Return') { $e.SuppressKeyPress = $true; Map-Load ([string]$script:panel.Tag.aFind.Text) } })
        $P.aNear.add_Click({ Map-Load '' }); $P.aStop.add_Click({ $script:wantStop = $true }); $P.aTravel.add_Click({ Map-Travel }); $P.aList.add_DoubleClick({ Map-Travel })
        $P.aWeb.add_Click({ $v = $script:panel.Tag.aList; $sn = if ($v.SelectedItems.Count) { [string]$v.SelectedItems[0].Text } else { [string]$script:sysKey }; Start-Process ('https://evefrontierplanner.com/map.html#sys=' + [uri]::EscapeDataString($sn)) })
        $tabs.add_SelectedIndexChanged({ $n = $script:panel.Tag.tabs.SelectedTab.Text; if ($n -eq 'System' -and -not $script:sysAt) { Sys-Load }; if ($n -eq 'Map' -and -not $script:mapAt) { Map-Load '' }; if ($n -eq 'PvE' -and -not $script:pveAt) { Pve-List }; if ($n -eq 'Fleet' -and -not $script:fleetAt) { Fleet-Load }; if ($n -eq 'Ship' -and -not $script:shipAt) { Ship-Load }; if ($n -eq 'Chat' -and -not $script:chatAt) { Chat-Load }; if ($n -eq 'Mining' -and -not $script:dockList.Count) { Dock-List } })
        # -- PvE: NPC ships, wrecks and containers around you
        $t8 = & $mkTab 'PvE'
        $P.eList = & $mkLV $t8 6 202 @(@('Name', 124), @('Kind', 70), @('Distance', 66), @('Heading', 66))
        $P.eLoot = & $mkBtn $t8 6 212 80 'Loot all' '#173a2a' 'Bottom,Left'
        $P.eLook = & $mkBtn $t8 90 212 90 'Look inside' '#18232e' 'Bottom,Left'
        $P.eAppr = & $mkBtn $t8 184 212 80 'Approach' '#18324a' 'Bottom,Left'
        $P.eRef = & $mkBtn $t8 268 212 66 'Refresh' '#18232e' 'Bottom,Left'
        $P.eStop = & $mkBtn $t8 6 242 70 'Stop' '#3a1b19' 'Bottom,Left'
        $P.eShoot = & $mkBtn $t8 80 242 90 'Shoot' '#5a1d1a' 'Bottom,Left'; $P.eShoot.FlatAppearance.BorderColor = & $C '#a03a32'; $P.eShoot.ForeColor = & $C '#ffd9d4'
        $P.eCease = & $mkBtn $t8 174 242 90 'Cease fire' '#18232e' 'Bottom,Left'
        $P.eScoop = New-Object System.Windows.Forms.CheckBox; $P.eScoop.Text = 'Auto-loot'; $P.eScoop.Location = New-Object System.Drawing.Point(268, 244); $P.eScoop.Size = New-Object System.Drawing.Size(70, 24); $P.eScoop.Anchor = 'Bottom,Left'; $P.eScoop.ForeColor = $TXT; $t8.Controls.Add($P.eScoop)
        $P.eScoop.add_CheckedChanged({ Scoop-Set 'pve' $script:panel.Tag.eScoop.Checked })
        $P.eShoot.add_Click({ $o = Pve-Sel; if ($o) { if ($o.kind -ne 'NPC ship') { Say 'Shoot is for NPC ships: pick one in the list' 'Yellow' } else { $script:wantPveShoot = $o } } })
        $P.eCease.add_Click({ $script:wantCb = 'cease' })
        $P.eWhere = & $mkLab $t8 6 272 222 30 8.5 $false '#9fd3ff' 'Bottom,Left,Right'
        $P.eMark = New-Object System.Windows.Forms.CheckBox; $P.eMark.Location = New-Object System.Drawing.Point(232, 270); $P.eMark.Size = New-Object System.Drawing.Size(104, 32); $P.eMark.Text = 'Mark picked in space'; $P.eMark.Anchor = 'Bottom,Right'; $P.eMark.ForeColor = $TXT; $P.eMark.Font = & $FNT 8 $true; $P.eMark.Checked = (Mark-Pref); $t8.Controls.Add($P.eMark)
        $P.eMark.add_CheckedChanged({ Mark-SetPref $script:panel.Tag.eMark.Checked }); $P.eWhere.Text = 'Pick something to see which way it is from your nose.'
        $P.eAppr.add_Click({ $o = Pve-Sel; if ($o) { $script:wantAppr = $o } })
        Mark-Menu $P.eList { Pve-Sel }
        $P.eList.add_SelectedIndexChanged({ if ($script:panel.Tag.eList.SelectedItems.Count) { $script:wantWhere = $true } })
        $P.eInfo = & $mkBox $t8 6 304 328 54 'Bottom,Left,Right'
        $P.eRef.add_Click({ Pve-List }); $P.eStop.add_Click({ $script:wantStop = $true })
        $P.eLoot.add_Click({ $o = Pve-Sel; if ($o) { if ($o.kind -eq 'NPC ship') { Say 'That is a ship, not something to loot' 'Yellow' } else { Go-Start 'loot' ([string]$o.ball_id) ([string]$o.name) } } })
        $P.eLook.add_Click({ $o = Pve-Sel; if ($o -and $o.kind -ne 'NPC ship') { $r = Read-One 'list_container' @{ ball_id = [string]$o.ball_id }; $P2 = $script:panel.Tag
            if ($r.ok) { $its = @(@($r.data)[0].items | Where-Object { $_ }); $P2.eInfo.Text = "$($o.name): " + $(if ($its.Count) { ($its | ForEach-Object { "$($_.quantity) $($_.type_name)" }) -join ', ' } else { 'empty' }) } else { $e = Ind-Err $r; $P2.eInfo.Text = $(if ($e -match 'unknown_object|No object') { "$($o.name) is too far to look inside from here: press Approach to fly to it, then Look inside" } else { "Can't look inside $($o.name): $e" }) } } })
        $P.eList.add_DoubleClick({ $script:panel.Tag.eLook.PerformClick() })
        # -- PvP: watch, and (only when you press Fire) lock, aim and fire at the ship you picked
        $t5 = & $mkTab 'PvP'
        $P.pList = & $mkLV $t5 6 118 @(@('Pilot', 104), @('Ship', 66), @('Tribe', 68), @('Dist', 46), @('Moving', 44)); $P.pList.Anchor = 'Top,Left,Right'
        $P.pDet = & $mkLab $t5 6 128 328 52 8.5 $false '#c7d2dc' $TL; $P.pDet.Text = 'Pick a ship: its hull stats show here, and its shield / armour / hull once you lock it. Right-click a pilot to set them (or their whole tribe) hostile or friendly: [H] hostile, [F] friendly, [T] your tribe. Moving: in = closing on you, out = moving away (m/s). More in Settings.'
        $P.pList.add_SelectedIndexChanged({ if ($script:panel.Tag.pList.SelectedItems.Count) { $script:wantPvpSel = $true } })
        Pvp-Menu $P.pList
        $P.pTgt = New-Object System.Windows.Forms.ComboBox; $P.pTgt.DropDownStyle = 'DropDownList'; $P.pTgt.Location = New-Object System.Drawing.Point(6, 192); $P.pTgt.Size = New-Object System.Drawing.Size(254, 22); $P.pTgt.Anchor = $TL; $P.pTgt.BackColor = $CARD; $P.pTgt.ForeColor = $TXT; $P.pTgt.FlatStyle = 'Flat'; $P.pTgt.TabStop = $false; $t5.Controls.Add($P.pTgt)
        $P.pTRef = & $mkBtn $t5 264 191 70 'Ships' '#18232e' 'Top,Right'
        $P.pWpn = New-Object System.Windows.Forms.ComboBox; $P.pWpn.DropDownStyle = 'DropDownList'; $P.pWpn.Location = New-Object System.Drawing.Point(6, 220); $P.pWpn.Size = New-Object System.Drawing.Size(328, 22); $P.pWpn.Anchor = $TL; $P.pWpn.BackColor = $CARD; $P.pWpn.ForeColor = $TXT; $P.pWpn.FlatStyle = 'Flat'; $P.pWpn.TabStop = $false; $t5.Controls.Add($P.pWpn)
        $P.pLock = & $mkBtn $t5 6 248 78 'Lock' '#18232e' 'Top,Left'; $P.pFire = & $mkBtn $t5 88 248 92 'Aim + fire' '#5a1d1a' 'Top,Left'
        $P.pCease = & $mkBtn $t5 184 248 74 'Cease' '#3a1b19' 'Top,Left'; $P.pUnlock = & $mkBtn $t5 262 248 72 'Unlock' '#18232e' 'Top,Left'
        $P.pCb = & $mkLab $t5 6 278 328 30 8.5 $false '#e0b46a' $TL; $P.pCb.Text = 'Pick a ship (press Ships to list them) and a weapon. Nothing fires until you press Aim + fire.'
        $P.pTRef.add_Click({ Cb-Load }); $P.pLock.add_Click({ $script:wantCb = 'lock' }); $P.pFire.add_Click({ $script:wantCb = 'fire' }); $P.pCease.add_Click({ $script:wantCb = 'cease' }); $P.pUnlock.add_Click({ $script:wantCb = 'unlock' })
        $P.pAlert = New-Object System.Windows.Forms.CheckBox; $P.pAlert.Text = 'Alert me when another ship comes within'; $P.pAlert.Location = New-Object System.Drawing.Point(6, 314); $P.pAlert.Size = New-Object System.Drawing.Size(250, 22); $P.pAlert.Anchor = 'Top,Left'; $P.pAlert.ForeColor = $TXT; $P.pAlert.Checked = $true; $t5.Controls.Add($P.pAlert)
        $P.pKm = New-Object System.Windows.Forms.NumericUpDown; $P.pKm.Location = New-Object System.Drawing.Point(258, 314); $P.pKm.Size = New-Object System.Drawing.Size(56, 22); $P.pKm.Anchor = 'Top,Left'; $P.pKm.Minimum = 1; $P.pKm.Maximum = 100000; $P.pKm.Value = 150; $t5.Controls.Add($P.pKm)
        $null = & $mkLab $t5 316 317 30 18 8.5 $false '#8696a7' 'Top,Left'; $t5.Controls[$t5.Controls.Count - 1].Text = 'km'
        $P.pFind = & $mkBtn $t5 6 340 170 'Find pilot by name...' '#18232e' 'Top,Left'; $P.pFind.add_Click({ Pilot-Find })
        $P.pHelp = & $mkLab $t5 6 370 328 60 8.5 $false '#8696a7' $TL
        $P.pHelp.Text = 'Ships around you, with their tribe (looked up on chain) and your standing: right-click to set a pilot or their whole tribe Hostile or Friendly; your tribe is friendly by itself and EFP Link never locks or fires at a friendly. Lock a ship to see its health live. Aim + fire asks first and stops on Cease, when the ship is gone, or when shots keep failing.'
        # keys line
        # -- Industry: your ship's printers and processors (start, queue, collect, pause, stop)
        $t6 = & $mkTab 'Industry'
        $lv = New-Object System.Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HideSelection = $false; $lv.MultiSelect = $false
        $lv.Location = New-Object System.Drawing.Point(6, 6); $lv.Size = New-Object System.Drawing.Size(328, 112); $lv.Anchor = $TL; $lv.BackColor = $CARD; $lv.ForeColor = $TXT; $lv.BorderStyle = 'None'; $lv.Font = & $FNT 8.5 $false
        [void]$lv.Columns.Add('Facility', 112); [void]$lv.Columns.Add('Job', 104); [void]$lv.Columns.Add('Runs', 50); [void]$lv.Columns.Add('Left', 56)
        $t6.Controls.Add($lv); $P.iList = $lv
        $P.iCollect = & $mkBtn $t6 6 122 78 'Collect' '#173a2a' 'Top,Left'
        $P.iPause = & $mkBtn $t6 88 122 78 'Pause' '#18232e' 'Top,Left'
        $P.iStop = & $mkBtn $t6 170 122 92 'Stop after run' '#3a1b19' 'Top,Left'
        $P.iRef = & $mkBtn $t6 266 122 68 'Refresh' '#18232e' 'Top,Left'
        $P.iRec = New-Object System.Windows.Forms.ComboBox; $P.iRec.DropDownStyle = 'DropDownList'; $P.iRec.Location = New-Object System.Drawing.Point(6, 158); $P.iRec.Size = New-Object System.Drawing.Size(250, 22); $P.iRec.Anchor = $TL
        $P.iRec.BackColor = $CARD; $P.iRec.ForeColor = $TXT; $P.iRec.FlatStyle = 'Flat'; $t6.Controls.Add($P.iRec)
        $P.iRuns = New-Object System.Windows.Forms.NumericUpDown; $P.iRuns.Location = New-Object System.Drawing.Point(262, 158); $P.iRuns.Size = New-Object System.Drawing.Size(72, 22); $P.iRuns.Anchor = 'Top,Right'; $P.iRuns.Minimum = 1; $P.iRuns.Maximum = 999; $P.iRuns.Value = 1; $t6.Controls.Add($P.iRuns)
        $P.iPrev = & $mkBtn $t6 6 186 78 'Preview' '#18232e' 'Top,Left'
        $P.iStart = & $mkBtn $t6 88 186 78 'Start' '#173a2a' 'Top,Left'
        $P.iQueue = & $mkBtn $t6 170 186 92 'Add to queue' '#18232e' 'Top,Left'
        $P.iClear = & $mkBtn $t6 266 186 68 'Clear q' '#18232e' 'Top,Left'
        $P.iAuto = New-Object System.Windows.Forms.CheckBox; $P.iAuto.Text = 'Collect finished jobs and start the next in the queue'; $P.iAuto.Location = New-Object System.Drawing.Point(6, 218); $P.iAuto.Size = New-Object System.Drawing.Size(226, 20); $P.iAuto.Anchor = $TL; $P.iAuto.ForeColor = $TXT; $P.iAuto.Checked = [bool](Set-Get 'indAuto' $false); $t6.Controls.Add($P.iAuto); $P.iAuto.Text = 'Run my queue by itself'
        $P.iAuto.add_CheckedChanged({ Set-Put 'indAuto' $script:panel.Tag.iAuto.Checked })
        # the planner's jobs wait in the queue until you press this: then they run in order, parts first, one after another
        $P.iPlanGo = & $mkBtn $t6 236 214 98 'Run planner jobs' '#173a2a' 'Top,Left'; $P.iPlanGo.add_Click({ Ind-PlanGo })
        # the game's own folders (Module, Component, Charge...), Printable now and a search, as its industry window has them
        $P.iCat = New-Object System.Windows.Forms.ComboBox; $P.iCat.DropDownStyle = 'DropDownList'; $P.iCat.Location = New-Object System.Drawing.Point(6, 240); $P.iCat.Size = New-Object System.Drawing.Size(116, 22); $P.iCat.Anchor = $TL; $P.iCat.BackColor = $CARD; $P.iCat.ForeColor = $TXT; $P.iCat.FlatStyle = 'Flat'; [void]$P.iCat.Items.Add('All'); $P.iCat.SelectedIndex = 0; $t6.Controls.Add($P.iCat)
        $P.iPrn = New-Object System.Windows.Forms.CheckBox; $P.iPrn.Text = 'Printable now'; $P.iPrn.Location = New-Object System.Drawing.Point(128, 240); $P.iPrn.Size = New-Object System.Drawing.Size(108, 22); $P.iPrn.Anchor = $TL; $P.iPrn.ForeColor = $TXT; $P.iPrn.Checked = $true; $t6.Controls.Add($P.iPrn)
        $P.iSrch = New-Object System.Windows.Forms.TextBox; $P.iSrch.Location = New-Object System.Drawing.Point(240, 240); $P.iSrch.Size = New-Object System.Drawing.Size(94, 22); $P.iSrch.Anchor = $TL; $P.iSrch.BackColor = $CARD; $P.iSrch.ForeColor = $TXT; $P.iSrch.BorderStyle = 'FixedSingle'; $t6.Controls.Add($P.iSrch)
        try { $tipI = New-Object System.Windows.Forms.ToolTip; $tipI.SetToolTip($P.iSrch, 'Search recipes by name') } catch {}
        $P.iCat.add_SelectedIndexChanged({ if (-not $script:indCatFill) { Ind-Filter } }); $P.iPrn.add_CheckedChanged({ Ind-Filter }); $P.iSrch.add_TextChanged({ Ind-Filter })
        $P.iInfo = & $mkBox $t6 6 264 328 94 $ALL
        $P.iList.add_SelectedIndexChanged({ if (-not $script:indRendering -and $script:panel.Tag.iList.SelectedItems.Count) { Ind-Recipes } })
        $P.iRef.add_Click({ $script:indDue = $true })
        $P.iCollect.add_Click({ $m = Ind-Sel; if ($m) { Ind-Do 'collect_output' @{ module_id = $m } 'Collect' } })
        $P.iPause.add_Click({ $m = Ind-Sel; if ($m) { $j = Ind-Job $m; if ($j -and $j.state -eq 'paused') { Ind-Do 'resume_job' @{ module_id = $m } 'Resume' } else { Ind-Do 'pause_job' @{ module_id = $m } 'Pause' } } })
        $P.iStop.add_Click({ $m = Ind-Sel; if ($m) { $r = [System.Windows.Forms.MessageBox]::Show('Stop this job after the run in progress? The runs after it never happen (their inputs come back when you collect). This cannot be undone.', 'EFP Link', 'YesNo', 'Warning'); if ($r -eq 'Yes') { Ind-Do 'stop_job' @{ module_id = $m } 'Stop after run' } } })
        $P.iPrev.add_Click({ $m = Ind-Sel; $rc = Ind-Rec; if ($m -and $rc) { $r = Ind-Read 'preview_recipe' @{ module_id = $m; recipe_id = $rc.id; runs = [int]$script:panel.Tag.iRuns.Value }; Ind-Show $r "Preview: $($rc.name) x$([int]$script:panel.Tag.iRuns.Value)" } })
        $P.iStart.add_Click({ $m = Ind-Sel; $rc = Ind-Rec; if ($m -and $rc) { Ind-Do 'start_job' @{ module_id = $m; recipe_id = $rc.id; runs = [int]$script:panel.Tag.iRuns.Value } "Start $($rc.name) x$([int]$script:panel.Tag.iRuns.Value)" } })
        $P.iRec.add_SelectedIndexChanged({ if ($script:indRecFill) { return }; $o = Ind-Rec -Quiet; if ($o) { $script:panel.Tag.iRuns.Value = [math]::Max(1, [math]::Min([math]::Max(1, [int]$o.cov), 999)) } })
        $P.iQueue.add_Click({ $m = Ind-Sel; $rc = Ind-Rec; if ($m -and $rc) { $k = [string]$m; if (-not $script:indQ[$k]) { $script:indQ[$k] = New-Object System.Collections.ArrayList }; [void]$script:indQ[$k].Add(@{ id = $rc.id; name = $rc.name; runs = [int]$script:panel.Tag.iRuns.Value }); Say "Queued $($rc.name) x$([int]$script:panel.Tag.iRuns.Value) on $(Ind-Name $m)" 'Cyan'; Ind-Render } })
        $P.iClear.add_Click({ $m = Ind-Sel; if ($m) { $script:indQ.Remove([string]$m); Ind-Render } })
        # -- Fleet: your fleet, broadcasts and the fleet's own commands
        $t9 = & $mkTab 'Fleet'
        $P.fInfo = & $mkLab $t9 6 4 328 18 8.5 $true '#9fd3ff' $TL
        $P.fList = & $mkLV $t9 24 110 @(@('Member', 150), @('Role', 90), @('', 70))
        $P.fList.Anchor = $TL
        $P.fWarp = & $mkBtn $t9 6 138 110 'Cast to member' '#173a2a' 'Top,Left'
        $P.fRegroup = & $mkBtn $t9 120 138 80 'Regroup' '#18232e' 'Top,Left'
        $P.fRef = & $mkBtn $t9 204 138 64 'Refresh' '#18232e' 'Top,Left'
        $P.fLeave = & $mkBtn $t9 272 138 62 'Leave' '#3a1b19' 'Top,Left'
        $bl = & $mkLab $t9 6 172 328 16 8.5 $true '#9fd3ff' $TL; $bl.Text = 'Broadcast to the fleet'
        $bx = 6; $by = 190
        foreach ($b in @(@('Enemy spotted', 'enemy_spotted', '#3a1b19'), @('Need backup', 'need_backup', '#3a1b19'), @('Hold position', 'hold_position', '#18232e'), @('In position', 'in_position', '#18232e'), @('My location', 'location', '#18232e'))) {
            $w = if ($b[0].Length -gt 11) { 108 } else { 100 }
            if ($bx + $w -gt 336) { $bx = 6; $by += 30 }
            $btn0 = & $mkBtn $t9 $bx $by $w $b[0] $b[2] 'Top,Left'; $btn0.Tag = $b[1]; $btn0.add_Click({ param($s) Fleet-Do 'fleet_broadcast' @{ kind = [string]$s.Tag } ("Broadcast: " + $s.Text) }); $bx += $w + 4
        }
        $P.fLog = & $mkBox $t9 6 256 328 102 $ALL
        $P.fRef.add_Click({ Fleet-Load })
        $P.fWarp.add_Click({ $v = $script:panel.Tag.fList; if (-not $v.SelectedItems.Count) { Say 'Pick a fleet member first' 'Yellow'; return }; $it = $v.SelectedItems[0]; Fleet-Do 'warp_to_member' @{ character_id = [string]$it.Tag; distance = 2500 } "Cast to $($it.Text)" })
        $P.fRegroup.add_Click({ Fleet-Do 'regroup_fleet' @{} 'Regroup' })
        $P.fLeave.add_Click({ $a = [System.Windows.Forms.MessageBox]::Show('Leave your fleet?', 'EFP Link', 'YesNo', 'Question'); if ($a -eq 'Yes') { Fleet-Do 'leave_fleet' @{} 'Leave fleet' } })
        # -- Chat: the game's message log (the game doesn't let programs read or post in chat channels)
        $t10 = & $mkTab 'Chat'
        $P.cLog = & $mkBox $t10 6 6 328 316 $ALL
        $P.cRef = & $mkBtn $t10 6 326 90 'Refresh' '#18232e' 'Bottom,Left'
        $P.cNote = & $mkLab $t10 100 330 234 30 7.5 $false '#8696a7' 'Bottom,Left,Right'; $P.cNote.Text = 'The game log and fleet broadcasts. Chat channels are not open to programs yet.'
        $P.cRef.add_Click({ Chat-Load })
        # -- Ship: fuel, and your modules (online / offline, activate / deactivate)
        $t11 = & $mkTab 'Ship'
        $P.hFuelL = & $mkLab $t11 6 4 328 18 9 $true '#dfe7ef' $TL
        $P.hFuel = New-Object System.Windows.Forms.ProgressBar; $P.hFuel.Location = New-Object System.Drawing.Point(6, 24); $P.hFuel.Size = New-Object System.Drawing.Size(328, 10); $P.hFuel.Anchor = $TL; $P.hFuel.Style = 'Continuous'; $t11.Controls.Add($P.hFuel)
        $P.hFill = & $mkBtn $t11 6 40 100 'Fill tank' '#173a2a' 'Top,Left'
        $P.hAuto = New-Object System.Windows.Forms.CheckBox; $P.hAuto.Text = 'Top up when below'; $P.hAuto.Location = New-Object System.Drawing.Point(112, 44); $P.hAuto.Size = New-Object System.Drawing.Size(130, 22); $P.hAuto.ForeColor = $TXT; $t11.Controls.Add($P.hAuto)
        $P.hPct = New-Object System.Windows.Forms.NumericUpDown; $P.hPct.Location = New-Object System.Drawing.Point(244, 44); $P.hPct.Size = New-Object System.Drawing.Size(52, 22); $P.hPct.Minimum = 5; $P.hPct.Maximum = 95; $P.hPct.Value = 50; $t11.Controls.Add($P.hPct)
        $null = & $mkLab $t11 298 47 30 18 8.5 $false '#8696a7' 'Top,Left'; $t11.Controls[$t11.Controls.Count - 1].Text = '%'
        $P.hOnly = New-Object System.Windows.Forms.CheckBox; $P.hOnly.Text = 'Only modules with an action'; $P.hOnly.Location = New-Object System.Drawing.Point(140, 72); $P.hOnly.Size = New-Object System.Drawing.Size(196, 20); $P.hOnly.ForeColor = $TXT; $P.hOnly.Checked = $true; $t11.Controls.Add($P.hOnly)
        # which fuel to load: a tank holds one fuel at a time (C and D don't mix), so only the one picked is loaded
        $P.hFType = New-Object System.Windows.Forms.ComboBox; $P.hFType.DropDownStyle = 'DropDownList'; $P.hFType.Location = New-Object System.Drawing.Point(6, 70); $P.hFType.Size = New-Object System.Drawing.Size(128, 22); $P.hFType.BackColor = $CARD; $P.hFType.ForeColor = $TXT; $P.hFType.FlatStyle = 'Flat'
        [void]$P.hFType.Items.AddRange(@('Load C-Fuel', 'Load D-Fuel')); $P.hFType.SelectedIndex = $(if ((Set-Get 'fuelType' 'D') -eq 'C') { 0 } else { 1 }); $t11.Controls.Add($P.hFType)
        $P.hFType.add_SelectedIndexChanged({ $ft = $(if ($script:panel.Tag.hFType.SelectedIndex -eq 0) { 'C' } else { 'D' }); Set-Put 'fuelType' $ft; Say "Fill tank / Top up now load $ft-Fuel only" 'Cyan' })
        # the ship you're flying, sections and modules, to the website's ship fitter (it opens and imports it; nothing leaves this PC but to your browser)
        $P.hToFit = & $mkBtn $t11 6 96 328 'Send this ship to the website fitter' '#1d2f45' 'Top,Left,Right'
        $P.hToFit.add_Click({ $d = Ship-Dump; if (-not $d.ok) { Say "Couldn't read your ship: $($d.why)" 'Yellow'; return }
            Say "Read $($d.ship): $(@($d.sections).Count) section(s), $(@($d.modules).Count) module(s). Opening the fitter to import it..." 'Cyan'; Start-Process 'https://evefrontierplanner.com/ship_fitter.html#fromgame' })
        $P.hList = & $mkLV $t11 126 164 @(@('Module', 150), @('State', 90), @('Group', 80)); $P.hList.MultiSelect = $true   # Ctrl-click / Shift-click / Ctrl+A pick several
        $P.hList.add_KeyDown({ param($s, $e) if ($e.Control -and $e.KeyCode -eq 'A') { foreach ($i in $s.Items) { $i.Selected = $true }; $e.SuppressKeyPress = $true } })
        $P.hAct = & $mkBtn $t11 6 294 80 'Activate' '#173a2a' 'Bottom,Left'
        $P.hDeact = & $mkBtn $t11 90 294 80 'Deactivate' '#18232e' 'Bottom,Left'
        $P.hOn = & $mkBtn $t11 174 294 50 'On' '#18232e' 'Bottom,Left'
        $P.hOff = & $mkBtn $t11 228 294 50 'Off' '#3a1b19' 'Bottom,Left'
        $P.hRef = & $mkBtn $t11 282 294 52 'Read' '#18232e' 'Bottom,Left'
        $P.hNote = & $mkLab $t11 6 326 328 32 7.5 $false '#8696a7' 'Bottom,Left,Right'; $P.hNote.Text = 'Ctrl-click or Shift-click to pick several modules (Ctrl+A for all). Weapons fire from the game, not here. Fuel loads from your cargo: only the fuel picked above (C and D can''t be mixed in a tank).'
        $P.hOnly.add_CheckedChanged({ Ship-Load })
        $P.hRef.add_Click({ Ship-Load }); $P.hFill.add_Click({ Ship-Fuel 'Fill tank' })
        $script:shipSel = { $v = $script:panel.Tag.hList; if (-not $v.SelectedItems.Count) { Say 'Pick a module first (Ctrl-click to pick several)' 'Yellow'; return @() }; return @($v.SelectedItems) }
        $P.hAct.add_Click({ Ship-Many (& $script:shipSel) 'activate_module' @{} 'Activate' 'active' $true })
        $P.hDeact.add_Click({ Ship-Many (& $script:shipSel) 'deactivate_module' @{} 'Deactivate' 'active' $false })
        $P.hOn.add_Click({ Ship-Many (& $script:shipSel) 'set_module_online' @{ online = $true } 'Online' '' $true })
        $P.hOff.add_Click({ $its = @(& $script:shipSel); if (-not $its.Count) { return }
            $what = $(if ($its.Count -eq 1) { $its[0].Text } else { "these $($its.Count) modules" })
            $a = [System.Windows.Forms.MessageBox]::Show("Take $what offline?", 'EFP Link', 'YesNo', 'Question'); if ($a -eq 'Yes') { Ship-Many $its 'set_module_online' @{ online = $false } 'Offline' '' $true } })
        $P.hList.add_DoubleClick({ $script:panel.Tag.hAct.PerformClick() })
        # -- Settings
        $t12 = & $mkTab 'Settings'
        $gl = & $mkLab $t12 6 6 328 18 9 $true '#9fd3ff' $TL; $gl.Text = 'PvP'
        $P.gEmpty = New-Object System.Windows.Forms.CheckBox; $P.gEmpty.Text = 'Show empty ships and assemblies (nobody aboard)'; $P.gEmpty.Location = New-Object System.Drawing.Point(6, 28); $P.gEmpty.Size = New-Object System.Drawing.Size(328, 22); $P.gEmpty.Anchor = $TL; $P.gEmpty.ForeColor = $TXT; $P.gEmpty.Checked = [bool](Set-Get 'pvpEmpty' $false); $t12.Controls.Add($P.gEmpty)
        $P.gMove = New-Object System.Windows.Forms.CheckBox; $P.gMove.Text = 'Mark moving ships (bold, with closing / away speed)'; $P.gMove.Location = New-Object System.Drawing.Point(6, 76); $P.gMove.Size = New-Object System.Drawing.Size(328, 22); $P.gMove.Anchor = $TL; $P.gMove.ForeColor = $TXT; $P.gMove.Checked = [bool](Set-Get 'pvpMove' $true); $t12.Controls.Add($P.gMove)
        $gl2 = & $mkLab $t12 6 152 140 20 9 $false '#dfe7ef' $TL; $gl2.Text = 'Rock and PvP list height'
        $P.gListH = New-Object System.Windows.Forms.ComboBox; $P.gListH.DropDownStyle = 'DropDownList'; $P.gListH.Location = New-Object System.Drawing.Point(150, 150); $P.gListH.Size = New-Object System.Drawing.Size(120, 22); $P.gListH.Anchor = $TL
        [void]$P.gListH.Items.AddRange(@('Normal', 'Tall', 'Taller', 'Tallest')); $P.gListH.SelectedIndex = [math]::Max(0, [math]::Min(3, [int](Set-Get 'listH' 0))); $t12.Controls.Add($P.gListH)
        $gl3 = & $mkLab $t12 6 176 328 30 8 $false '#8696a7' $TL; $gl3.Text = 'Taller lists push the buttons under them down (scroll the tab to reach them). Make the window wider to widen the lists.'
        $P.gListH.add_SelectedIndexChanged({ Set-Put 'listH' $script:panel.Tag.gListH.SelectedIndex; List-Heights })
        $gl4 = & $mkLab $t12 6 214 328 18 9 $true '#9fd3ff' $TL; $gl4.Text = 'Files'
        $P.gDir = & $mkBtn $t12 6 236 160 'Open my EFP Link folder' '#1d2a38' 'Top,Left'; $P.gDir.add_Click({ try { Start-Process explorer.exe -ArgumentList ('"' + $dl + '"') } catch {} })
        $P.gLnk = & $mkBtn $t12 170 236 164 'Make a desktop shortcut' '#1d2a38' 'Top,Left'; $P.gLnk.add_Click({ [void](Efp-Shortcut) })
        $gl5 = & $mkLab $t12 6 268 328 44 8 $false '#8696a7' $TL; $gl5.Text = "$dl`r`nREADME.txt there says which files are needed. Readings made while no map page is open wait there until one is."
        $gn = & $mkLab $t12 6 102 328 44 8 $false '#8696a7' $TL; $gn.Text = 'Moving is worked out from how fast their distance to you changes between list updates (every 5 s), so it is relative to your ship: if you are flying, still ships can look like they move.'
        $P.gFriend = New-Object System.Windows.Forms.CheckBox; $P.gFriend.Text = 'Show friendlies (your tribe, pilots and tribes set friendly, your own)'; $P.gFriend.Location = New-Object System.Drawing.Point(6, 52); $P.gFriend.Size = New-Object System.Drawing.Size(328, 22); $P.gFriend.Anchor = $TL; $P.gFriend.ForeColor = $TXT; $P.gFriend.Checked = [bool](Set-Get 'pvpFriend' $true); $t12.Controls.Add($P.gFriend)
        $P.gFriend.add_CheckedChanged({ Set-Put 'pvpFriend' $script:panel.Tag.gFriend.Checked; try { Cb-Load } catch {} })
        $P.gEmpty.add_CheckedChanged({ Set-Put 'pvpEmpty' $script:panel.Tag.gEmpty.Checked; try { Cb-Load } catch {} })
        $P.gMove.add_CheckedChanged({ Set-Put 'pvpMove' $script:panel.Tag.gMove.Checked; try { Pvp-Fill } catch {} })
        # the tab strip: one button per tab, in two rows that stay put. Click to open a tab; hold and drag to move it (the order is kept)
        $strip = New-Object System.Windows.Forms.FlowLayoutPanel; $strip.Location = New-Object System.Drawing.Point(6, 48); $strip.Size = New-Object System.Drawing.Size(368, 54); $strip.Anchor = $TL
        $strip.WrapContents = $true; $strip.BackColor = $BG; $f.Controls.Add($strip); $P.strip = $strip
        foreach ($pg in @($tabs.TabPages)) {
            $b = New-Object System.Windows.Forms.Button; $b.Text = $pg.Text; $b.Tag = $pg; $b.AutoSize = $true; $b.AutoSizeMode = 'GrowAndShrink'; $b.MinimumSize = New-Object System.Drawing.Size(40, 24)
            $b.Margin = New-Object System.Windows.Forms.Padding(1); $b.Padding = New-Object System.Windows.Forms.Padding(3, 0, 3, 0); $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = & $C '#2a3a4a'; $b.ForeColor = $TXT; $b.BackColor = & $C '#141d26'; $b.Font = & $FNT 8.5 $false
            $b.add_MouseDown({ param($s, $e) if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { $script:dragBtn = $s; $script:tabsMoved = $false } })
            $b.add_MouseMove({ param($s, $e) if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left -or $script:dragBtn -ne $s) { return }
                $st = $script:panel.Tag.strip; $pt = $st.PointToClient([System.Windows.Forms.Cursor]::Position); $tg = $st.GetChildAtPoint($pt)
                if ($tg -and $tg -ne $s -and $tg -is [System.Windows.Forms.Button]) { $st.Controls.SetChildIndex($s, $st.Controls.GetChildIndex($tg)); $script:tabsMoved = $true } })
            $b.add_MouseUp({ param($s, $e) $script:dragBtn = $null; if ($script:tabsMoved) { $script:tabsMoved = $false; Tabs-Save } })
            $b.add_Click({ param($s) $script:panel.Tag.tabs.SelectedTab = $s.Tag; Tabs-Paint })
            [void]$strip.Controls.Add($b)
        }
        $tabs.add_SelectedIndexChanged({ Tabs-Paint })
        # bottom buttons (the same as the hotkeys; hover one to see its key)
        $tip = New-Object System.Windows.Forms.ToolTip
        $mkSmall = { param($x, $w, $t, $k) $b = New-Object System.Windows.Forms.Button; $b.Location = New-Object System.Drawing.Point($x, 496); $b.Size = New-Object System.Drawing.Size($w, 24); $b.Text = $t
            $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = & $C '#2a3a4a'; $b.BackColor = & $C '#141d26'; $b.ForeColor = & $C '#b8c4d0'; $b.Font = & $FNT 8 $false; $b.Anchor = 'Bottom,Left'; $f.Controls.Add($b); $tip.SetToolTip($b, $k); $b }
        $P.kHide = & $mkSmall 8 62 'Hide' 'Hide the panel. Ctrl+Shift+O, or double-click the EFP Link icon by the clock, brings it back.'
        $P.kThru = & $mkSmall 74 100 'Click-through' 'Clicks pass through the panel to the game. Ctrl+Shift+L, or right-click the EFP Link icon by the clock, to use the panel again.'
        $P.kFade = & $mkSmall 178 90 'See-through' 'More or less see-through (Ctrl+Shift+I)'
        $P.kMore = & $mkSmall 272 80 'More...' 'Console, stay on top, quit'
        $P.kHide.add_Click({ [EfpPanelForm]::Last = 1 })
        $P.kThru.add_Click({ [EfpPanelForm]::Last = 2 })
        $P.kFade.add_Click({ [EfpPanelForm]::Last = 3 })
        $P.kMore.add_Click({ $script:panel.ContextMenuStrip.Show($script:panel.Tag.kMore, (New-Object System.Drawing.Point(0, 0)), [System.Windows.Forms.ToolStripDropDownDirection]::AboveRight) })
        # actions (each only sets a flag or repeats a request you made from the website)
        $P.cont.add_Click({ if ($script:dv -and $script:dv.wait) { $script:dv.cont = $true; Say 'Continue pressed in the panel' 'Cyan' } })
        $stopIt = { $script:wantStop = $true }
        $P.stop.add_Click($stopIt); $P.mStop.add_Click($stopIt)
        $P.plan.add_Click({ Start-Process 'https://evefrontierplanner.com/planner.html' })
        $mapIt = { Start-Process 'https://evefrontierplanner.com/map.html' }
        $P.mMap.add_Click($mapIt); $P.sMap.add_Click($mapIt)
        $P.mAgain.add_Click({ if ($script:pl.state -in $Busy) { Say 'Something is already running: stop it first' 'Yellow' } elseif ($script:lastMine) { $script:wantMine = $script:lastMine; Say 'Mine again pressed in the panel' 'Cyan' } else { Say 'No mining run started yet in this session: start one from the map' 'Yellow' } })
        $P.sRead.add_Click({ $script:wantRefresh = $true })
        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        [void]$menu.Items.Add('Show / hide the console (full log)', $null, { $h = [EfpPanelForm]::GetConsoleWindow(); $script:conShown = -not $script:conShown; [void][EfpPanelForm]::ShowWindow($h, $(if ($script:conShown) { 5 } else { 0 })) })
        [void]$menu.Items.Add('Keep on top of other windows', $null, { $script:panel.TopMost = -not $script:panel.TopMost; Say $(if ($script:panel.TopMost) { 'Panel stays on top' } else { 'Panel no longer stays on top' }) 'DarkGray' })
        [void]$menu.Items.Add('Reset the tab order', $null, { try { Remove-Item -LiteralPath $script:tabFile -ErrorAction SilentlyContinue } catch {}; Say 'Tab order reset: restart EFP Link to see the original order' 'DarkGray' })
        [void]$menu.Items.Add('Quit EFP Link', $null, { $script:panel.Close() })
        $f.ContextMenuStrip = $menu
        $f.add_FormClosing({ $script:quit = $true; try { $script:tray.Visible = $false; $script:tray.Dispose() } catch {} })
        # the tray icon (by the clock) always answers, even while clicks pass through the panel
        $script:tray = New-Object System.Windows.Forms.NotifyIcon; $script:tray.Icon = (Efp-IconObj 16); $script:tray.Text = 'EFP Link'; $script:tray.Visible = $true
        $tm = New-Object System.Windows.Forms.ContextMenuStrip
        [void]$tm.Items.Add('Show the panel', $null, { [EfpPanelForm]::Last = 11 })
        [void]$tm.Items.Add('Click-through off (use the panel)', $null, { [EfpPanelForm]::Last = 12 })
        [void]$tm.Items.Add('Show / hide the console', $null, { $h = [EfpPanelForm]::GetConsoleWindow(); $script:conShown = -not $script:conShown; [void][EfpPanelForm]::ShowWindow($h, $(if ($script:conShown) { 5 } else { 0 })) })
        [void]$tm.Items.Add('Quit EFP Link', $null, { $script:panel.Close() })
        $script:tray.ContextMenuStrip = $tm; $script:tray.add_MouseDoubleClick({ [EfpPanelForm]::Last = 11 })
        $f.Tag = $P; $script:panel = $f; List-Heights
        $f.Show(); $f.Dark(); Tabs-Restore
        # once, the first time 8.82 or newer starts: say where EFP Link's files now live (and offer to open the folder)
        if ($dl -ne $oldDl -and -not (Set-Get 'dataNote' $false)) {
            Set-Put 'dataNote' $true
            $dnMsg = "EFP Link now keeps its files in a folder of their own:`r`n$dl`r`n`r`n" + $(if ($script:dataMoved.Count) { "$($script:dataMoved.Count) files were moved there from your Downloads folder. " } else { '' }) + "README.txt in that folder says what each file is, and which old EFP files in Downloads you can delete.`r`n`r`nYou can open it any time from the Settings tab. Open the folder now?"
            $dnAns = [System.Windows.Forms.MessageBox]::Show($dnMsg, 'EFP Link: new folder for its files', 'YesNo', 'Information')
            if ($dnAns -eq 'Yes') { try { Start-Process explorer.exe -ArgumentList ('"' + $dl + '"') } catch {} }
        }
        Say "Files: $dl (Settings tab: Open my EFP Link folder)" 'DarkGray'
        # once: offer a desktop shortcut with EFP Link's icon (the .cmd itself can't have one). Later: Settings, Make a desktop shortcut
        if (-not (Set-Get 'lnkAsk' $false)) { Set-Put 'lnkAsk' $true
            if ($env:EFP_SELF -and -not (Test-Path -LiteralPath (Efp-ShortcutPath))) {
                $la = [System.Windows.Forms.MessageBox]::Show("Put an EFP Link shortcut on your desktop?`r`n`r`nIt has EFP Link's own icon and starts this copy:`r`n$($env:EFP_SELF)`r`n`r`nYou can pin it to the taskbar or Start from there. (Later: Settings tab, Make a desktop shortcut.)", 'EFP Link: desktop shortcut', 'YesNo', 'Question')
                if ($la -eq 'Yes') { [void](Efp-Shortcut) } } }
        $MOD = 0x0002 -bor 0x0004 -bor 0x4000
        [void][EfpPanelForm]::RegisterHotKey($f.Handle, 1, $MOD, 0x4F); [void][EfpPanelForm]::RegisterHotKey($f.Handle, 2, $MOD, 0x4C); [void][EfpPanelForm]::RegisterHotKey($f.Handle, 3, $MOD, 0x49)
        $script:through = $false; $script:alphaI = 0; $script:conShown = $false
        $P.log.Text = (@($script:plog) -join "`r`n")
        # the panel is the window now: the console goes out of sight (right-click the panel to bring it back)
        [void][EfpPanelForm]::ShowWindow([EfpPanelForm]::GetConsoleWindow(), 0)
        Panel-Update -Force
    } catch { $script:panel = $null; Say "Couldn't open the panel ($_): carrying on in this window." 'Yellow' }
}
# ---- industry: your ship's printers and processors. Reads go through the read-only connection; starting, collecting,
# pausing and stopping go through 'EFP Planner Industry' (observe + industry), paired once when you first use it.
$IndProgram = 'EFP Planner Industry'; $IndScopes = 'observe,industry'
$IndCmds = @('list_industry', 'list_recipes', 'preview_recipe', 'start_job', 'collect_output', 'pause_job', 'resume_job', 'stop_job')   # the only things it may ever send
$script:indPaired = $null; $script:indPairAt = [datetime]::MinValue
$script:ic = New-Conn $IndProgram
$script:ind = @(); $script:indQ = @{}; $script:indAt = [datetime]::MinValue; $script:indDue = $true; $script:indRec = @{}; $script:indMsg = ''
function Ind-Name($m) { $x = @($script:ind | Where-Object { [string]$_.module_id -eq [string]$m })[0]; if ($x) { [string]$x.name } else { "module $m" } }
function Ind-Job($m) { $x = @($script:ind | Where-Object { [string]$_.module_id -eq [string]$m })[0]; if ($x) { $x.job } else { $null } }
function Ind-Sel { $P = $script:panel.Tag; if ($P.iList.SelectedItems.Count) { return [string]$P.iList.SelectedItems[0].Tag }; Say 'Pick a printer or processor in the list first' 'Yellow'; return $null }
# the recipe list starts with "- pick a recipe -": nothing is picked for you, so Start / Add to queue never use a recipe you didn't choose
function Ind-Rec([switch]$Quiet) { $P = $script:panel.Tag; $i = $P.iRec.SelectedIndex - 1; if (-not $P.iList.SelectedItems.Count) { return $null }; $m = [string]$P.iList.SelectedItems[0].Tag; $l = @($script:indRec[$m]); if ($i -ge 0 -and $i -lt $l.Count) { return $l[$i] }; if (-not $Quiet) { Say 'Pick a recipe in the list first' 'Yellow' }; return $null }
function Ind-Err($r) { $t = ''; try { $t = (@($r.data) | ForEach-Object { if ($_ -is [string]) { $_ } else { $_ | ConvertTo-Json -Compress -Depth 6 } }) -join ' ' } catch {}; if ($r.error) { $t = "$($r.error.message) $t" }; return $t.Trim() }
function Ind-Pair {
    Conn-Stop $script:ic
    try { Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$IndProgram`"", '--scopes', $IndScopes) -WindowStyle Hidden | Out-Null } catch {}
    Say "In the game, a window asks to allow '$IndProgram' (observe, industry): click Allow, then try again." 'Yellow'
}
function Ind-Read($name, $params) {
    $r = $null
    try { if (-not $script:ic.proc -or $script:ic.proc.HasExited) { Conn-Start $script:ic }; $r = Conn-Tool $script:ic 'call_command' @{ name = $name; params = $params } } catch { $r = [ordered]@{ ok = $false; error = @{ message = "$_" }; data = @() } }
    if (-not $r.ok) { $e = Ind-Err $r
        if ($e -match 'not_paired|scope_denied|not paired|NotPaired|unknown program|no answer') {
            $script:indPaired = $false
            $msg = "Industry needs '$IndProgram' to be allowed in the game (observe, industry)."
            if (((Get-Date) - $script:indPairAt).TotalMinutes -ge 3) { $script:indPairAt = Get-Date; Ind-Pair; $msg += ' A window in the game asks now: click Allow. This tab fills in once it is allowed.' } else { $msg += ' Click Allow in the game window, then press Refresh.' }
            try { $script:panel.Tag.iInfo.Text = $msg } catch {}
        } else { try { $script:panel.Tag.iInfo.Text = "Couldn't read the facilities: $e" } catch {} } }
    else { $script:indPaired = $true }
    return $r
}
function Ind-Do($name, $params, $what) {
    if ($IndCmds -notcontains $name) { return $false }
    $r = $null
    try { if (-not $script:ic.proc -or $script:ic.proc.HasExited) { Conn-Start $script:ic }; $r = Conn-Tool $script:ic 'call_command' @{ name = $name; params = $params } } catch { $r = [ordered]@{ ok = $false; error = @{ message = "$_" }; data = @() } }
    $e = if ($r.ok) { '' } else { Ind-Err $r }
    if ($r.ok) { Say "Industry: $what done" 'Green'; Ind-Show $r $what }
    elseif ($e -match 'not_paired|scope_denied|not paired|NotPaired') { Say "Industry: '$IndProgram' isn't allowed yet." 'Yellow'; Ind-Pair }
    else { Say "Industry: $what refused: $e" 'Yellow'; $script:indMsg = "$what refused: $e"; try { $script:panel.Tag.iInfo.Text = $script:indMsg } catch {} }
    $script:indDue = $true; return [bool]$r.ok
}
function Ind-Show($r, $title) {
    try {
        $L = @($title); $d = @($r.data)[0]
        if (-not $r.ok) { $L += 'Refused: ' + (Ind-Err $r) }
        elseif ($d) {
            if ($d.runs) { $L += "Runs: $($d.runs)$(if ($d.max_runs) { " (most here: $($d.max_runs))" })" }
            if ($d.seconds) { $L += "Takes: $([TimeSpan]::FromSeconds([double]$d.seconds).ToString('hh\:mm\:ss'))" }
            foreach ($o in @($d.outputs)) { if ($o) { $L += "Makes: $($o.quantity) $($o.type_name)$(if ($o.name -and -not $o.type_name) { $o.name })$(if ($o.skipped) { ' (nothing: these stacks carry too little)' })" } }
            foreach ($i in @($d.inputs)) { if ($i) { foreach ($dr in @($i.draws)) { if ($dr) { $L += "Takes: $($dr.takes) from $($dr.type_name)$(if ($dr.holds) { " (of $($dr.holds))" })" } } } }
            foreach ($o in @($d.items + $d.returned)) { if ($o) { $L += "Got: $($o.quantity) $($o.type_name)" } }
            if ($d.note) { $L += [string]$d.note }
        }
        $script:panel.Tag.iInfo.Text = $L -join "`r`n"
    } catch {}
}
function Ind-Recipes {
    try {
        $P = $script:panel.Tag; if (-not $P.iList.SelectedItems.Count) { return }; $m = [string]$P.iList.SelectedItems[0].Tag
        $r = Ind-Read 'list_recipes' @{ module_id = $m; only_runnable = $false }
        $l = @(); if ($r.ok) { $l = @(@($r.data)[0].recipes | Where-Object { $_ } | ForEach-Object { $ot = ''; $on = ''; try { $ot = [string]@($_.outputs_per_run)[0].type_id; $on = [string]@($_.outputs_per_run)[0].name } catch {}; $rn = [string]$_.name
            # the game lists what a recipe makes (Lantern makes the Cast Torch), so show and search by that
            @{ id = $_.recipe_id; name = $(if ($on) { $on } else { $rn }); rname = $rn; max = [int]$_.max_runs; cov = [int]$_.runs_covered; secs = [double]$_.run_seconds; out = $ot } }) }
        $script:indAll[$m] = $l
        if ($script:indRecMod -ne $m) { $script:indCatFill = $true; try { $P.iCat.SelectedIndex = 0 } catch {}; $script:indCatFill = $false }
        Ind-Filter
    } catch {}
}
# what the recipe list shows: the folder (the output's category, from CCP's public list of game types), Printable now, search
function Ind-Cat($x) { $c = $script:typeCat[[string]$x.out]; if ($c) { return $c }; return 'Other' }
function Ind-Filter {
    try {
        $P = $script:panel.Tag; if (-not $P.iList.SelectedItems.Count) { return }; $m = [string]$P.iList.SelectedItems[0].Tag
        $all = @($script:indAll[$m]); $cat = [string]$P.iCat.SelectedItem; $q = $P.iSrch.Text.Trim()
        # the folder list: the categories this facility's recipes make
        $cats = @($all | ForEach-Object { Ind-Cat $_ } | Sort-Object -Unique)
        $script:indCatFill = $true; $P.iCat.BeginUpdate(); $P.iCat.Items.Clear(); [void]$P.iCat.Items.Add('All'); foreach ($c in $cats) { [void]$P.iCat.Items.Add($c) }; $ci = [math]::Max(0, $P.iCat.Items.IndexOf($cat)); $P.iCat.SelectedIndex = $ci; $P.iCat.EndUpdate(); $script:indCatFill = $false; $cat = [string]$P.iCat.SelectedItem
        $l = @($all | Where-Object { (-not $P.iPrn.Checked -or $_.cov -ge 1) -and ($cat -eq 'All' -or (Ind-Cat $_) -eq $cat) -and (-not $q -or $_.name -like "*$q*" -or $_.rname -like "*$q*") })
        # the same facility again: keep the recipe and runs you picked
        $keepId = $null; $keepRuns = $null; if ($script:indRecMod -eq $m) { $o = Ind-Rec -Quiet; if ($o) { $keepId = [string]$o.id; $keepRuns = $P.iRuns.Value } }
        $script:indRec[$m] = $l; $script:indRecFill = $true; $P.iRec.Items.Clear(); $script:indRecMod = $m; [void]$P.iRec.Items.Add('- pick a recipe -')
        foreach ($x in $l) { [void]$P.iRec.Items.Add("$($x.name)$(if ($x.rname -and $x.rname -ne $x.name) { " [recipe: $($x.rname)]" })  $(if ($x.cov -lt 1) { '(missing inputs)' } else { "(covers $($x.cov) run$(if ($x.cov -ne 1) { 's' }), $([math]::Round($x.secs)) s each)" })") }
        $ki = -1; if ($keepId) { for ($k = 0; $k -lt $l.Count; $k++) { if ([string]$l[$k].id -eq $keepId) { $ki = $k; break } } }
        if ($ki -ge 0) { $P.iRec.SelectedIndex = $ki + 1; $P.iRuns.Value = $keepRuns }
        else { $P.iRec.SelectedIndex = 0; $P.iRuns.Value = 1 }
        $script:indRecFill = $false
        $nr = @($all | Where-Object { $_.cov -ge 1 }).Count; $qq = if ($script:indQ.ContainsKey($m)) { @($script:indQ[$m]) } else { @() }
        $P.iInfo.Text = "$(Ind-Name $m): showing $($l.Count) of $($all.Count) recipes ($nr printable now)." + $(if (-not $script:typeCat.Count) { ' Folders fill in once the game types are read.' } else { '' }) + $(if ($qq.Count) { $gq = [ordered]@{}; foreach ($q1 in $qq) { $k1 = $(if ($q1.src -eq 'plan') { "$($q1.name)$(if ($q1.pname -and $q1.pname -ne $q1.name) { ' = ' + $q1.pname }) (from the planner's Add to production: waits for Run planner jobs)" } else { [string]$q1.name }); $null = [string]$q1.name; if (-not $gq.Contains($k1)) { $gq[$k1] = @(0, 0) }; $gq[$k1] = @(($gq[$k1][0] + [int]$q1.runs), ($gq[$k1][1] + 1)) }; "`r`nQueued: " + (($gq.Keys | ForEach-Object { "$_ x$($gq[$_][0])$(if ($gq[$_][1] -gt 1) { " ($($gq[$_][1]) jobs)" })" }) -join ', ') } else { '' })
    } catch {}
}
# CCP's public list of game types (World API: name, category, group), read once and kept a week in the EFP Link folder, for the folders
$script:typeCat = @{}; $script:indAll = @{}; $script:typesTask = $null; $script:typesAt = [datetime]::MinValue
function Types-Tick {
    if ($script:typeCat.Count -or $script:typesTask -eq 'done') { return }
    $f = Join-Path $dl 'efp_types.json'
    if (-not $script:typesTask) {
        try { if ((Test-Path $f) -and ((Get-Date) - (Get-Item $f).LastWriteTime).TotalDays -lt 7) { $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $script:typeCat[$p.Name] = [string]$p.Value }; if ($script:typeCat.Count) { $script:typesTask = 'done'; Ind-Filter; return } } } catch {}
        if (((Get-Date) - $script:typesAt).TotalMinutes -lt 10) { return }; $script:typesAt = Get-Date
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
        try { $wc = New-Object System.Net.WebClient; $script:typesTask = $wc.DownloadStringTaskAsync([uri]"$WorldApi/v2/types?limit=1000&offset=0") } catch { $script:typesTask = $null }
        return }
    if ($script:typesTask -is [string] -or -not $script:typesTask.IsCompleted) { return }
    $tk = $script:typesTask; $script:typesTask = $null
    if ($tk.IsFaulted -or $tk.IsCanceled) { return }
    try { $j = $tk.Result | ConvertFrom-Json; $o = [ordered]@{}; foreach ($t in @($j.data)) { if ($t.id -and $t.categoryName) { $script:typeCat[[string]$t.id] = [string]$t.categoryName; $o[[string]$t.id] = [string]$t.categoryName } }
        if ($o.Count) { ConvertTo-Json -InputObject $o -Compress | Set-Content -LiteralPath $f -Encoding UTF8; $script:typesTask = 'done'; Ind-Filter } } catch {}
}
function Ind-Render {
    try {
        $P = $script:panel.Tag; $lv = $P.iList; $sel = if ($lv.SelectedItems.Count) { [string]$lv.SelectedItems[0].Tag } else { '' }
        # the list is rebuilt every 15 s: that must not count as you picking a facility (it reset your recipe)
        $script:indRendering = $true
        $lv.BeginUpdate(); $lv.Items.Clear()
        foreach ($x in $script:ind) {
            $j = $x.job; $q = @($script:indQ[[string]$x.module_id]).Count
            $it = New-Object System.Windows.Forms.ListViewItem([string]$x.name)
            $q = if ($script:indQ.ContainsKey([string]$x.module_id)) { @($script:indQ[[string]$x.module_id]).Count } else { 0 }
            $jt = if ($j) { "$($j.recipe)$(if ($j.state -ne 'running') { ' - ' + $j.state })" } elseif (-not $x.online) { 'offline' } else { 'idle' }
            if ($q) { $qp = @($script:indQ[[string]$x.module_id] | Where-Object { $_.src -eq 'plan' }).Count; $jt += $(if ($qp -eq $q) { " (+$q planner)" } else { " (+$q)" }) }
            [void]$it.SubItems.Add($jt); [void]$it.SubItems.Add($(if ($j) { "$([int]$j.runs_done)/$([int]$j.runs)" } else { '' })); [void]$it.SubItems.Add($(if ($j -and $j.seconds_left) { [TimeSpan]::FromSeconds([double]$j.seconds_left).ToString('mm\:ss') } elseif ($j -and $j.state -eq 'ready') { 'ready' } else { '' }))
            $it.Tag = [string]$x.module_id; if ($j -and $j.state -eq 'ready') { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#7ee8a8') }
            [void]$lv.Items.Add($it); if ([string]$x.module_id -eq $sel) { $it.Selected = $true }
        }
        $lv.EndUpdate(); $script:indRendering = $false
        if ($lv.Items.Count -and -not $lv.SelectedItems.Count -and -not $script:indPicked) { $script:indPicked = $true; $lv.Items[0].Selected = $true }
        $j = if ($sel) { Ind-Job $sel } else { $null }
        $P.iCollect.Enabled = [bool]($j -and $j.state -eq 'ready'); $P.iPause.Enabled = [bool]($j -and $j.state -in @('running', 'paused')); $P.iPause.Text = $(if ($j -and $j.state -eq 'paused') { 'Resume' } else { 'Pause' }); $P.iStop.Enabled = [bool]($j -and $j.state -in @('running', 'paused'))
    } catch { $script:indRendering = $false; try { $script:panel.Tag.iList.EndUpdate() } catch {}; Say "Industry list: $_" 'Yellow' }
}
# every 15 s (and after anything you do): read the facilities, collect what's ready and start the next in the queue
# ---- the planner's Shortages, sent with "Add to production": each made item goes in the queue of a facility that has a recipe
# making it (parts first, as the website orders them), split into jobs of at most the recipe's max runs. Sending again replaces
# what the planner queued before (your own queued jobs stay); an empty list takes them all out.
$script:indPlanRun = $false; $script:indPlanBusy = @{}
function Ind-PlanLeft { foreach ($k in @($script:indQ.Keys)) { foreach ($q in @($script:indQ[$k])) { if ($q.src -eq 'plan') { return $true } } }; return $false }
function Ind-PlanBlocked($seq) {
    foreach ($v in @($script:indPlanBusy.Values)) { if ([int]$v -lt $seq) { return $true } }
    foreach ($k in @($script:indQ.Keys)) { foreach ($q in @($script:indQ[$k])) { if ($q.src -eq 'plan' -and [int]$q.seq -lt $seq) { return $true } } }
    return $false
}
function Ind-PlanGo {
    if (-not (Ind-PlanLeft)) { Say 'No planner jobs in the queue (switch on Add to production in the planner''s Shortages first)' 'Yellow'; return }
    $a = [System.Windows.Forms.MessageBox]::Show("Run the planner's jobs now? They start one after another, parts first, and use the materials in your storage.", 'EFP Link', 'YesNo', 'Question'); if ($a -ne 'Yes') { return }
    $script:indPlanRun = $true; $script:indDue = $true; Say 'Planner jobs: running, parts first' 'Cyan'
}
$script:wantIndPlan = $null; $script:indPlanLast = ''; $script:indRecIds = @{}; $script:indModRecs = @{}; $script:indRecAt = [datetime]::MinValue
# the planner sends recipe ids and run counts (the same recipes as the game's): each goes to a facility that has that recipe
function Ind-PlanTick {
    if ($null -eq $script:wantIndPlan) { return }; $items = @(@($script:wantIndPlan.items) | Where-Object { $_ -and $_.recipe_id -and [int]$_.runs -gt 0 }); $script:wantIndPlan = $null
    $key = ($items | ForEach-Object { "$($_.recipe_id):$($_.runs):$($_.module_id):$($_.module):$($_.seq)" }) -join ','; if ($key -eq $script:indPlanLast) { return }; $script:indPlanLast = $key
    if ($script:indPlanRun -or $script:indPlanBusy.Count) { $script:indPlanLast = ''; $script:wantIndPlan = [pscustomobject]@{ items = $items }; return }   # a run in progress: the new list waits until it's done
    $gone = 0; foreach ($k in @($script:indQ.Keys)) { $l = $script:indQ[$k]; for ($i = $l.Count - 1; $i -ge 0; $i--) { if ($l[$i].src -eq 'plan') { $l.RemoveAt($i); $gone++ } } }
    if (-not $items.Count) { if ($gone) { Say "Planner: took its jobs out of the Industry queue" 'DarkGray' }; try { Ind-Render } catch {}; return }
    if (-not @($script:ind).Count) { $r = Ind-Read 'list_industry' @{}; if ($r.ok) { $script:ind = @(@($r.data)[0].modules | Where-Object { $_ }) } }
    if (-not @($script:ind).Count) { Say "Planner: no printers or processors to queue on (are you in your ship at your base, with the Industry program paired?)" 'Yellow'; return }
    # which facility has which recipe: read once, again after 10 minutes or when a recipe isn't found
    $need = @($items | ForEach-Object { [string]$_.recipe_id })
    if (((Get-Date) - $script:indRecAt).TotalMinutes -gt 10 -or @($need | Where-Object { -not $script:indRecIds.ContainsKey($_) }).Count) {
        $script:indRecIds = @{}; $script:indModRecs = @{}; $script:indRecAt = Get-Date
        foreach ($x in @($script:ind)) { $m = [string]$x.module_id; $rr = Ind-Read 'list_recipes' @{ module_id = $m; only_runnable = $false }; if (-not $rr.ok) { continue }; $script:indModRecs[$m] = @{}
            foreach ($rc in @(@($rr.data)[0].recipes)) { $rid = [string]$rc.recipe_id; if (-not $rid) { continue }; $ent = @{ m = $m; max = $(if ([int]$rc.max_runs -gt 0) { [int]$rc.max_runs } else { 1000 }); name = [string]$rc.name }
                $script:indModRecs[$m][$rid] = $ent; if (-not $script:indRecIds.ContainsKey($rid)) { $script:indRecIds[$rid] = $ent } } } }
    $n = 0; $seq = 0; $miss = New-Object System.Collections.ArrayList
    $onPick = 0
    foreach ($it in $items) { if ([int]$it.seq -gt 0) { $seq = [int]$it.seq } else { $seq++ }; $rid = [string]$it.recipe_id
        # the module the planner put it on (by game id, then by name), if that one has the recipe; otherwise any facility here that has it
        $e = $null; $want = [string]$it.module_id; $wname = [string]$it.module
        foreach ($x in @($script:ind)) { $m = [string]$x.module_id; if (-not $script:indModRecs.ContainsKey($m) -or -not $script:indModRecs[$m].ContainsKey($rid)) { continue }
            $ids = @($m, [string]$x.item_id, [string]$x.id) | Where-Object { $_ }
            if (($want -and ($ids -contains $want)) -or ($wname -and [string]$x.name -eq $wname)) { $e = $script:indModRecs[$m][$rid]; $onPick++; break } }
        if (-not $e) { $e = $script:indRecIds[$rid] }
        # safety: the game's recipe with that id must be the thing the planner meant (ids can differ between game versions)
        if ($e -and $e.name -and $it.name) { $gW = @(([string]$e.name).ToLower() -split '[^a-z0-9]+' | Where-Object { $_.Length -ge 3 }); $pW = @(([string]$it.name).ToLower() -split '[^a-z0-9]+' | Where-Object { $_.Length -ge 3 })
            if ($gW.Count -and $pW.Count -and -not @($pW | Where-Object { $gW -contains $_ }).Count) { Say "Planner: skipped $($it.name): recipe $rid is '$($e.name)' in the game, not what the planner meant" 'Yellow'; continue } }
        if (-not $e) { if (-not $miss.Contains([string]$it.name)) { [void]$miss.Add([string]$it.name) }; continue }
        $runs = [int]$it.runs; if (-not $script:indQ[$e.m]) { $script:indQ[$e.m] = New-Object System.Collections.ArrayList }
        while ($runs -gt 0) { $j = [math]::Min($runs, $e.max); [void]$script:indQ[$e.m].Add(@{ id = [int]$it.recipe_id; name = $(if ($e.name) { $e.name } else { [string]$it.name }); runs = $j; src = 'plan'; seq = $seq; pname = [string]$it.name }); $runs -= $j; $n++ } }
    if (-not $onPick -and @($items | Where-Object { $_.module_id }).Count) { Say ("Planner: no step matched a module by id. Game module ids here: " + ((@($script:ind) | ForEach-Object { "$($_.name)=$($_.module_id)" }) -join ', ') + " / planner sent: " + ((@($items | Select-Object -First 3) | ForEach-Object { "$($_.module)=$($_.module_id)" }) -join ', ')) 'DarkGray' }
    Say "Planner: queued $n job(s) from your work plan ($onPick of $($items.Count) steps on the module you picked). Nothing starts until you press Run planner jobs (Industry tab)" 'Cyan'
    if ($miss.Count) { Say "Planner: none of your facilities here has the recipe for $($miss -join ', ')" 'Yellow' }
    try { Ind-Render } catch {}
}
function Ind-Tick {
    if (-not $script:panel -or $script:panel.IsDisposed) { return }
    # only once you've opened the Industry tab (so nothing asks to be allowed in the game before you use it)
    $onTab = $false; try { $onTab = $script:panel.Tag.tabs.SelectedTab.Text -eq 'Industry' } catch {}
    if (-not $onTab -and -not $script:indPaired) { return }
    # off the Industry tab it only keeps reading while there's something to watch: a job, something queued, or planner jobs running
    if (-not $onTab -and -not $script:indDue) { $busy = [bool]$script:indPlanRun; if (-not $busy) { foreach ($x in @($script:ind)) { if ($x.job) { $busy = $true; break } } }
        if (-not $busy) { foreach ($k in @($script:indQ.Keys)) { if (@($script:indQ[$k]).Count) { $busy = $true; break } } }; if (-not $busy) { return } }
    if (-not $script:indDue -and ((Get-Date) - $script:indAt).TotalSeconds -lt $(if ($script:indPaired -eq $false) { 30 } else { 15 })) { return }
    $script:indDue = $false; $script:indAt = Get-Date
    if (-not $script:indSaid) { $script:indSaid = $true; Say 'Industry: reading your printers and processors' 'Cyan'; try { $script:panel.Tag.iInfo.Text = 'Reading your printers and processors...' } catch {} }
    $r = Ind-Read 'list_industry' @{}; if (-not $r.ok) { Say ('Industry: the game refused the read: ' + (Ind-Err $r)) 'Yellow'; return }
    $script:ind = @(@($r.data)[0].modules | Where-Object { $_ })
    if (-not $script:indCount -or $script:indCount -ne $script:ind.Count) { $script:indCount = $script:ind.Count; Say "Industry: $($script:ind.Count) facilities" 'Green'; if (-not $script:ind.Count) { try { $script:panel.Tag.iInfo.Text = 'The game listed no printers or processors for this ship.' } catch {} } }
    $auto = $script:panel.Tag.iAuto.Checked
    if ($auto -or $script:indPlanRun) {
        foreach ($x in $script:ind) {
            $k = [string]$x.module_id; $j = $x.job
            if ($j -and $j.state -eq 'ready' -and ($auto -or $script:indPlanBusy.ContainsKey($k))) { if (Ind-Do 'collect_output' @{ module_id = $k } "Collect on $($x.name)") { $j = $null } }
            if (-not $j) { [void]$script:indPlanBusy.Remove($k) }
            if (-not $j -and $x.online -and $script:indQ.ContainsKey($k) -and $script:indQ[$k].Count) { $n = $script:indQ[$k][0]
                # planner jobs: only after you pressed Run planner jobs, and only once the jobs before them (their parts) are done
                if ($n.src -eq 'plan') { if (-not $script:indPlanRun -or (Ind-PlanBlocked ([int]$n.seq))) { continue } }
                elseif (-not $auto) { continue }
                $script:indQ[$k].RemoveAt(0); if (Ind-Do 'start_job' @{ module_id = $k; recipe_id = $n.id; runs = $n.runs } "Start $($n.name) x$($n.runs) on $($x.name)") { if ($n.src -eq 'plan') { $script:indPlanBusy[$k] = [int]$n.seq } } }
        }
        if ($script:indPlanRun -and -not (Ind-PlanLeft) -and -not $script:indPlanBusy.Count) { $script:indPlanRun = $false; Say 'Planner jobs: all done' 'Green' }
        if ($script:indDue) { $r = Ind-Read 'list_industry' @{}; if ($r.ok) { $script:ind = @(@($r.data)[0].modules | Where-Object { $_ }) }; $script:indDue = $false }
    }
    Ind-Render
}
# ---- System and Map tabs (reads only; casting and stargate trips go through the pilot, as from the website)
$script:sysAt = $null; $script:mapAt = $null; $script:sysT = @(); $script:mapS = @()
# ---- evade Locus: a Locus (a module on someone's ship or base) catches casts landing near it that arrive from the way
# it faces, so a trap is set facing the usual straight line in. Evading casts first to a point off to the side, then
# into the target from that angle. Every catch is remembered (efp_locus_seen.json in the EFP Link folder) and later evades
# come in from as far away from those ways as they can.
function Ship-Pos { $ss = Read-One 'get_ship_state' @{}; try { $p = @($ss.data[0].position | ForEach-Object { [double]$_ }); if ($p.Count -eq 3) { return $p } } catch {}; return $null }
function V-Norm($v) { $l = [math]::Sqrt($v[0] * $v[0] + $v[1] * $v[1] + $v[2] * $v[2]); if ($l -lt 1e-9) { return $null }; return @(($v[0] / $l), ($v[1] / $l), ($v[2] / $l)) }
function V-Cross($a, $b) { return @(($a[1] * $b[2] - $a[2] * $b[1]), ($a[2] * $b[0] - $a[0] * $b[2]), ($a[0] * $b[1] - $a[1] * $b[0])) }
function V-Dot($a, $b) { return $a[0] * $b[0] + $a[1] * $b[1] + $a[2] * $b[2] }
function Locus-Seen { $f = Join-Path $dl 'efp_locus_seen.json'; try { if (Test-Path $f) { return @((Get-Content -LiteralPath $f -Raw | ConvertFrom-Json) | Where-Object { $_ }) } } catch {}; return @() }
function Locus-Caught {
    $here = Ship-Pos; $from = $script:castFrom; if (-not $here) { return }
    $dir = $null; if ($from) { $dir = V-Norm @(($here[0] - $from[0]), ($here[1] - $from[1]), ($here[2] - $from[2])) }
    $L = @(Locus-Seen) + @([pscustomobject]@{ sys = (Sys-Now); at = (Get-Date).ToString('yyyy-MM-dd HH:mm'); pos = $here; dir = $dir })
    try { ConvertTo-Json -InputObject @($L | Select-Object -Last 200) -Depth 5 | Set-Content -LiteralPath (Join-Path $dl 'efp_locus_seen.json') -Encoding UTF8 } catch {}
    Pilot-Log "Locus trap remembered in $(Sys-Now): evades will come in from another way" 'Red'
    try { $script:panel.Tag.yInfo.Text = "CAUGHT by a Locus here. Remembered: Evade Locus will avoid this way in." } catch {}
}
function Short-Km { try { $P = $script:panel.Tag; if ($P.yShort.Checked) { return [int]$P.yShortN.Value } } catch {}; return 0 }
# the straight line from the ship to a cast target: plotted without turning the ship, so its direction can be read
function Target-Line($tid, $name) {
    $pos = Ship-Pos; if (-not $pos) { Say "Couldn't read where your ship is" 'Yellow'; return $null }
    $script:pl.mode = 'travel'
    if (-not (Pilot-Ready -Fresh)) { Say "The pilot program isn't answering ($($script:plWhy)): press Pair all" 'Yellow'; return $null }
    $r = Pilot-Cmd 'cast_plot' @{ target_id = [string]$tid; align = $false }
    if (-not $r.ok) { Say "Couldn't plot $name ($(Cmd-Why $r))" 'Yellow'; return $null }
    $dv = $null; try { $pd = @($r.data)[0]; $dv = @($(if ($pd.plot.direction) { $pd.plot.direction } else { $pd.direction }) | ForEach-Object { [double]$_ }) } catch {}
    if (-not $dv -or $dv.Count -ne 3) { $cs = Cast-Status; try { $dv = @($cs.plot.direction | ForEach-Object { [double]$_ }) } catch {} }
    $dv = if ($dv -and $dv.Count -eq 3) { V-Norm $dv } else { $null }
    $q = Read-One 'get_cast_quote' @{ target_id = [string]$tid }; $dist = 0.0; try { $dist = [double](@($q.data)[0].distance) } catch {}
    try { Pilot-Cmd 'cast_abort' @{} | Out-Null } catch {}
    if (-not $dv -or $dist -lt 1000) { Say "Couldn't read the line to $name" 'Yellow'; return $null }
    return @{ pos = $pos; dir = $dv; dist = $dist; tgt = @(($pos[0] + $dv[0] * $dist), ($pos[1] + $dv[1] * $dist), ($pos[2] + $dv[2] * $dist)) }
}
# a point on that line, km short of the target (a target closer than that: cast straight there)
function Short-Point($tid, $name, $km) {
    $ln = Target-Line $tid $name; if (-not $ln) { return $null }
    $go = $ln.dist - $km * 1000.0
    if ($go -lt 1000) { Say "$name is closer than $km km: casting straight there" 'DarkGray'; $script:wantTravel = @{ route = @(); dest = @{ target_id = [string]$tid; name = $name; sys = [string]$script:sysKey } }; return $null }
    Say "Casting to $km km short of $name" 'Cyan'
    return @(($ln.pos[0] + $ln.dir[0] * $go), ($ln.pos[1] + $ln.dir[1] * $go), ($ln.pos[2] + $ln.dir[2] * $go))
}
function Evade-Plan($tid, $name) {
    $P = $script:panel.Tag
    $pos = Ship-Pos; if (-not $pos) { Say "Evade Locus: couldn't read where your ship is" 'Yellow'; return $null }
    $script:pl.mode = 'travel'
    if (-not (Pilot-Ready -Fresh)) { Say "Evade Locus: the pilot program isn't answering ($($script:plWhy)): press Pair all" 'Yellow'; return $null }
    # the straight line in: plot the cast without turning, read its direction; the quote gives the distance
    $r = Pilot-Cmd 'cast_plot' @{ target_id = [string]$tid; align = $false }
    if (-not $r.ok) { Say "Evade Locus: couldn't plot $name ($(Cmd-Why $r))" 'Yellow'; return $null }
    $d = $null; try { $pd = @($r.data)[0]; $d = @($(if ($pd.plot.direction) { $pd.plot.direction } else { $pd.direction }) | ForEach-Object { [double]$_ }) } catch {}
    if (-not $d -or $d.Count -ne 3) { $s = Cast-Status; try { $d = @($s.plot.direction | ForEach-Object { [double]$_ }) } catch {} }
    $d = if ($d -and $d.Count -eq 3) { V-Norm $d } else { $null }
    $q = Read-One 'get_cast_quote' @{ target_id = [string]$tid }; $dist = 0.0; try { $dist = [double](@($q.data)[0].distance) } catch {}
    try { Pilot-Cmd 'cast_abort' @{} | Out-Null } catch {}
    if (-not $d -or $dist -lt 5000) { Say "Evade Locus: couldn't read the line to $name" 'Yellow'; return $null }
    $tgtP = @(($pos[0] + $d[0] * $dist), ($pos[1] + $d[1] * $dist), ($pos[2] + $d[2] * $dist))
    $deg = switch ($P.yEvA.SelectedIndex) { 1 { 60 } 2 { 135 } default { 90 } }; $th = $deg * [math]::PI / 180
    $Lg = [math]::Max($dist * 0.5, 2000000.0)
    # two ways at right angles to the line; the way in turns round it
    $ref = if ([math]::Abs($d[1]) -lt 0.9) { @(0, 1, 0) } else { @(1, 0, 0) }; $u1 = V-Norm (V-Cross $d $ref); $u2 = V-Cross $d $u1
    $seen = @(Locus-Seen | Where-Object { $_.dir -and $_.pos -and (Sys-Same ([string]$_.sys) (Sys-Now)) -and ([math]::Sqrt([math]::Pow([double]$_.pos[0] - $tgtP[0], 2) + [math]::Pow([double]$_.pos[1] - $tgtP[1], 2) + [math]::Pow([double]$_.pos[2] - $tgtP[2], 2)) -lt 3e9) })
    $start = Get-Random -Minimum 0 -Maximum 360; $best = $null; $bestS = -9.0
    for ($k = 0; $k -lt 12; $k++) {
        $ph = ($start + 30 * $k) * [math]::PI / 180; $u = @(($u1[0] * [math]::Cos($ph) + $u2[0] * [math]::Sin($ph)), ($u1[1] * [math]::Cos($ph) + $u2[1] * [math]::Sin($ph)), ($u1[2] * [math]::Cos($ph) + $u2[2] * [math]::Sin($ph)))
        $a = @(($d[0] * [math]::Cos($th) + $u[0] * [math]::Sin($th)), ($d[1] * [math]::Cos($th) + $u[1] * [math]::Sin($th)), ($d[2] * [math]::Cos($th) + $u[2] * [math]::Sin($th)))   # the way the last cast travels
        $wpt = @(($tgtP[0] - $a[0] * $Lg), ($tgtP[1] - $a[1] * $Lg), ($tgtP[2] - $a[2] * $Lg))
        $hop = [math]::Sqrt([math]::Pow($wpt[0] - $pos[0], 2) + [math]::Pow($wpt[1] - $pos[1], 2) + [math]::Pow($wpt[2] - $pos[2], 2)); if ($hop -lt 1000) { continue }
        $qq = Read-One 'get_cast_quote' @{ target_id = 0; distance = [math]::Round($hop); x = $wpt[0]; y = $wpt[1]; z = $wpt[2] }; if (-not $qq.ok) { continue }; $qd = @($qq.data)[0]; if (-not $qd.castable) { continue }
        $arr = 1.0; try { if ($null -ne $qd.arrival) { $arr = [double]$qd.arrival } } catch {}; if ($arr -lt 0.9) { continue }
        # score: as far from every way a Locus caught a cast here as possible (1 = straight opposite); no catches: the first clear one
        $sc = 1.0; foreach ($x in $seen) { $c = V-Dot $a @([double]$x.dir[0], [double]$x.dir[1], [double]$x.dir[2]); $sc = [math]::Min($sc, -$c) }
        if ($sc -gt $bestS) { $bestS = $sc; $best = $wpt; $bestDir = $a }
        if (-not $seen.Count) { break }
    }
    if (-not $best) { Say "Evade Locus: no clear side point for $name (something big in each line tried): cast straight, or move and try again" 'Yellow'; return $null }
    Say "Evade Locus: casting to a point off to the side first, then into $name at $deg deg off the straight line$(if ($seen.Count) { " (away from $($seen.Count) Locus catch(es) remembered there)" })" 'Cyan'
    return @{ side = $best; tgt = $tgtP; dir = $bestDir }
}
# ---- Your spots: hubs (Set hub), mining spots (Mark this spot) and saved spots (System tab), kept in the EFP Link folder
# (efp_spots.json). Shown in the System tab of their system and on the website's map (as your waypoints, to share from there).
function Spot-SaveHere {
    $pos = Ship-Pos; if (-not $pos) { Say "Couldn't read where your ship is (in space, in your ship?)" 'Yellow'; return }
    $sy = Sys-Now; try { Add-Type -AssemblyName Microsoft.VisualBasic } catch {}
    $n = [Microsoft.VisualBasic.Interaction]::InputBox("A name for this spot in ${sy}:", 'EFP Link: save spot', "Spot $((Get-Date).ToString('MMM d HH:mm'))"); if (-not $n -or -not $n.Trim()) { return }
    $o = Spot-Add 'saved' $n.Trim() $sy $pos ''; if ($o) { Say "Saved spot: $($o.name) in $sy" 'Green'; Sys-Load }
}
function Spot-Act($what) {
    $nd = $script:panel.Tag.yList.SelectedNode
    if ($nd -and [string]$nd.Tag -like 'wspot:*') { Say "That's a tribe or website spot: change or delete it on the website's map (EFP Link only casts to it)" 'Yellow'; return }
    if ($nd -and $nd.Tag -and [string]$nd.Tag -notlike 'spot:*' -and $what -in 'delete', 'rename') { Say "$($nd.ToolTipText) is a place from the game (a site, star, gate or planet): it can't be $(if ($what -eq 'delete') { 'deleted' } else { 'renamed' }) and comes back on every scan. Only Your spots can (save one here with 'Save spot here')." 'Yellow'; return }
    if (-not $nd -or [string]$nd.Tag -notlike 'spot:*') { Say 'Pick one of Your spots in the list first' 'Yellow'; return }
    $o = Spot-Find ([string]$nd.Tag).Substring(5); if (-not $o) { Sys-Load; return }
    switch ($what) {
        'delete' { $a = [System.Windows.Forms.MessageBox]::Show("Delete the spot '$($o.name)'? (It goes from the website's map too.)", 'EFP Link', 'YesNo', 'Question'); if ($a -ne 'Yes') { return }
            [void](Spot-Del $o.id); Say "Deleted spot: $($o.name)" 'DarkGray'; Sys-Load }
        'rename' { try { Add-Type -AssemblyName Microsoft.VisualBasic } catch {}; $n = [Microsoft.VisualBasic.Interaction]::InputBox('New name:', 'EFP Link: rename spot', [string]$o.name); if (-not $n -or -not $n.Trim()) { return }
            $o.name = $n.Trim(); Spots-Save; Sys-Load }
        'share' { $o | Add-Member -NotePropertyName share -NotePropertyValue $true -Force; Spots-Save; Sys-Load
            Say "Sharing $($o.name) with your tribe: the planner website does it the next time it's open and live on this PC (the tribe map's key lives in your browser). Tribemates then see it in their System tab." 'Cyan' }
        'unshare' { $o | Add-Member -NotePropertyName share -NotePropertyValue $false -Force; Spots-Save; Sys-Load; Say "$($o.name) won't be shared again. To take it off the tribe map, delete it there (Map, its system, your waypoints)." 'DarkGray' }
        'fleet' {
            # the game's fleet broadcasts name an object, not a point in space: a hub (an assembly) can go out as "warp to"
            if ($o.ball) { Fleet-Do 'fleet_broadcast' @{ kind = 'warp_to'; ball_id = [string]$o.ball } "warp to $($o.name)" }
            else { Say "The game's fleet broadcasts can only name an object (an assembly, a gate, a site), not a point in space. Share it with the fleet from the website instead: it's in your waypoints on the map for this system (Share)." 'Yellow' } }
    }
}
function Sys-Load {
    try {
        $P = $script:panel.Tag; $P.yInfo.Text = 'Reading where a cast can take you...'; Panel-Pump
        # every page of them (the game lists 60 at a time)
        $r = Read-One 'list_cast_targets' @{}; $script:sysAt = Get-Date
        if (-not $r.ok) { $P.yInfo.Text = "The game didn't list cast targets: $(Ind-Err $r)"; return }
        $script:sysT = @(Cast-Targets | Where-Object { $_ -and $_.kind -ne 'system' })
        # distances in light seconds, as on the website's solar system map; places at about the same distance form a folder,
        # named after the planet or moon in it (they usually sit around one), so they're easy to find on the map
        $LSEC = 299792458.0; $v = $P.yList; $v.BeginUpdate(); $v.Nodes.Clear()
        # what each place is, from the system map (stargate, star, planet, moon, Lagrange point, site)
        $kind = @{}; $mi = Read-One 'get_map_info' @{}; try { foreach ($c in @(@($mi.data)[0].celestials)) { $kind[[string]$c.item_id] = [string]$c.kind } } catch {}
        $fmt = { param($m) $x = [double]$m / 299792458.0; if ($x -ge 100) { '{0:N0} ls' -f $x } elseif ($x -ge 0.1) { '{0:N2} ls' -f $x } else { Panel-Dist $m } }
        $cls = ''; try { $cls = [string]@(@(@($mi.data)[0].body) | Where-Object { [string]$_.caption -eq 'Spectral Class' })[0].text } catch {}
        $fold = [ordered]@{ gate = @('Stargates', $true); star = @('Stars', $true); site = @('Places (sites)', $true); body = @('Planets, moons and Lagrange points', $false) }
        $by = @{ gate = @(); star = @(); site = @(); body = @() }
        foreach ($t in @($script:sysT | Sort-Object { [double]$_.distance })) {
            $k = $kind[[string]$t.target_id]; $nm = [string]$t.name
            $g = if ($k -eq 'stargate' -or $nm -match '^Stargate') { 'gate' } elseif ($k -eq 'stellar_object' -or $nm -match ' - S\d+$') { 'star' } elseif ($k -in @('planet', 'moon', 'lagrange_point')) { 'body' } else { 'site' }
            $by[$g] += $t }
        # bookmarks your tribe shared (and waypoints made on the website), handed over by the website while it's open and live
        $wsp = @(); try { if ($script:webSpots -and (Sys-Same ([string]$script:webSpots.sys) ([string]$script:sysKey))) { $wsp = @($script:webSpots.list) } } catch {}
        if ($wsp.Count) { $fw = $v.Nodes.Add("Tribe & website spots   ($($wsp.Count))"); $fw.NodeFont = New-Object System.Drawing.Font('Segoe UI', 8.75, [System.Drawing.FontStyle]::Bold); $fw.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#a5d6a7')
            $pp1 = Ship-Pos; $wi = 0
            foreach ($o in $wsp) { $dd = ''; try { if ($pp1) { $dd = & $fmt ([math]::Sqrt([math]::Pow([double]$o.m[0] - $pp1[0], 2) + [math]::Pow([double]$o.m[1] - $pp1[1], 2) + [math]::Pow([double]$o.m[2] - $pp1[2], 2))) } } catch {}
                $lab = "$($o.name)$(if ($o.by) { " (by $($o.by))" })"
                $nd = $fw.Nodes.Add("$lab   $dd"); $nd.Tag = 'wspot:' + $wi; $nd.Name = 'spot'; $nd.ToolTipText = [string]$o.name; $nd.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#c8ecc9'); $wi++ }
            $fw.Expand() }
        $sp = @(Spots-Get | Where-Object { Sys-Same ([string]$_.sys) ([string]$script:sysKey) })
        if ($sp.Count) { $fn = $v.Nodes.Add("Your spots   ($($sp.Count))"); $fn.NodeFont = New-Object System.Drawing.Font('Segoe UI', 8.75, [System.Drawing.FontStyle]::Bold); $fn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ffd27a')
            $pp0 = Ship-Pos
            foreach ($o in $sp) { $dd = ''; try { if ($pp0) { $dd = & $fmt ([math]::Sqrt([math]::Pow([double]$o.m[0] - $pp0[0], 2) + [math]::Pow([double]$o.m[1] - $pp0[1], 2) + [math]::Pow([double]$o.m[2] - $pp0[2], 2))) } } catch {}
                $lab = "$(switch ([string]$o.kind) { 'hub' { 'Hub: ' } 'mining' { 'Mining: ' } default { '' } })$($o.name)$(if ($o.share) { ' (shared)' })"
                $nd = $fn.Nodes.Add("$lab   $dd"); $nd.Tag = 'spot:' + [string]$o.id; $nd.Name = 'spot'; $nd.ToolTipText = $lab; $nd.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ffe2a8') }
            $fn.Expand() }
        foreach ($g in $fold.Keys) {
            $its = @($by[$g]); if (-not $its.Count) { continue }
            $fn = $v.Nodes.Add("$($fold[$g][0])   ($($its.Count))"); $fn.NodeFont = New-Object System.Drawing.Font('Segoe UI', 8.75, [System.Drawing.FontStyle]::Bold); $fn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#9fd3ff')
            foreach ($t in $its) { $nm = [string]$t.name
                $shown = switch ($g) { 'gate' { if ($nm -match '^Stargate') { $nm } else { "Stargate to $nm" } } 'star' { "Star $(if ($nm -match ' - (S\d+)$') { $Matches[1] } else { $nm })$(if ($cls) { " ($cls)" })" } default { $nm } }
                $warn = if ($nm -match 'Okryda|Reliquary|Domination') { 'NPC' } elseif ($g -eq 'gate') { 'gate' } else { '' }
                $nd = $fn.Nodes.Add("$shown   $(& $fmt $t.distance)$(if ($warn -eq 'NPC') { '   NPC' })"); $nd.Tag = [string]$t.target_id; $nd.Name = $warn; $nd.ToolTipText = $shown
                if ($warn -eq 'NPC') { $nd.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ff9b94') } elseif ($warn -eq 'gate') { $nd.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#c9a2ff') } }
            if ($fold[$g][1]) { $fn.Expand() } }
        $v.EndUpdate()
        $fs = ''; try { $pp = @($script:reads['get_ship_state'].data[0].position); if ($pp.Count -eq 3) { $fs = ' You are {0:N0} ls from the star.' -f ([math]::Sqrt([double]$pp[0] * $pp[0] + [double]$pp[1] * $pp[1] + [double]$pp[2] * $pp[2]) / $LSEC) } } catch {}
        $script:sysNote = "$($script:sysKey): $($script:sysT.Count) places, in light seconds from you (NPC = defended by NPC factions).$fs"
        $P.yInfo.Text = $script:sysNote
    } catch { try { $script:panel.Tag.yList.EndUpdate() } catch {}; Say "System tab: $_" 'Yellow' }
}
function Sys-Cast {
    $v = $script:panel.Tag.yList; $nd = $v.SelectedNode
    if (-not $nd -or -not $nd.Tag) { Say 'Pick a place in the list first (open a folder to see its places)' 'Yellow'; return }
    if ($script:pl.state -in $Busy) { Say 'Something is already running: stop it first' 'Yellow'; return }
    $nm = [string]$nd.ToolTipText
    if ([string]$nd.Tag -like 'wspot:*' -or [string]$nd.Tag -like 'spot:*') {
        if ([string]$nd.Tag -like 'wspot:*') { $o = $null; try { $o = @($script:webSpots.list)[[int]([string]$nd.Tag).Substring(6)] } catch {} }
        else { $o = Spot-Find ([string]$nd.Tag).Substring(5) }
        if (-not $o) { Say 'That spot is gone: press Refresh' 'Yellow'; return }
        $m = @($o.m | ForEach-Object { [double]$_ }); $km = Short-Km
        if ($km -gt 0) { $pp0 = Ship-Pos; if ($pp0) { $dl2 = [math]::Sqrt([math]::Pow($m[0] - $pp0[0], 2) + [math]::Pow($m[1] - $pp0[1], 2) + [math]::Pow($m[2] - $pp0[2], 2)); $go = $dl2 - $km * 1000.0
            if ($go -gt 1000) { $f2 = $go / $dl2; $m = @(($pp0[0] + ($m[0] - $pp0[0]) * $f2), ($pp0[1] + ($m[1] - $pp0[1]) * $f2), ($pp0[2] + ($m[2] - $pp0[2]) * $f2)); $nm = "$km km short of $nm" } } }
        if ($script:panel.Tag.yEvade.Checked) { Say 'Evade Locus works on the game''s places, not your saved spots: casting straight' 'Yellow' }
        Say "Cast to $nm pressed in the panel" 'Cyan'; $script:wantTravel = @{ route = @(); dest = @{ m = $m; name = $nm; sys = [string]$script:sysKey } }; return }
    if ($nd.Name -eq 'NPC') { $a = [System.Windows.Forms.MessageBox]::Show("$nm is defended by an NPC faction. Cast there anyway?", 'EFP Link', 'YesNo', 'Warning'); if ($a -ne 'Yes') { return } }
    Say "Cast to $nm pressed in the panel" 'Cyan'
    $tgt = @{ route = @(); dest = @{ target_id = [string]$nd.Tag; name = $nm; sys = [string]$script:sysKey } }
    if ($script:panel.Tag.yEvade.Checked) { $script:wantEvade = $tgt; return }
    if ((Short-Km) -gt 0) { $script:wantShort = $tgt; return }
    $script:wantTravel = $tgt
}
function Map-Load($q) {
    try {
        $P = $script:panel.Tag; $script:mapAt = Get-Date; $script:mapQ = $q
        # Nearby: by stargate, systems within 3 jumps; in a straight line, the nearest known stars by light years (any, gate or not)
        $line = $P.aHow -and $P.aHow.SelectedIndex -eq 1
        $pp = if ($q) { @{ query = $q; limit = 25 } } elseif ($line) { @{ limit = 25 } } else { @{ max_jumps = 3; limit = 25 } }
        $r = Read-One 'list_known_systems' $pp
        if (-not $r.ok) { $P.aHelp.Text = "The game didn't list systems: $(Ind-Err $r)"; return }
        $d = @($r.data)[0]; $script:mapS = @($d.systems | Where-Object { $_ })
        $v = $P.aList; $v.BeginUpdate(); $v.Items.Clear()
        foreach ($s in $script:mapS) {
            $it = New-Object System.Windows.Forms.ListViewItem([string]$s.name)
            [void]$it.SubItems.Add($(if ($null -ne $s.stargate_jumps) { [string]$s.stargate_jumps } else { 'none' })); [void]$it.SubItems.Add($(if ($null -ne $s.distance_ly) { '{0:N1}' -f [double]$s.distance_ly } elseif ($null -ne $s.distance) { '{0:N1}' -f [double]$s.distance } else { '' }))
            [void]$it.SubItems.Add((@($s.via) | Where-Object { $_ } | ForEach-Object { if ($_ -is [string]) { $_ } else { [string]$_.name } }) -join ' > ')
            if ($null -eq $s.stargate_jumps) { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#8696a7') }
            $it.Tag = $s; [void]$v.Items.Add($it)
        }
        $v.EndUpdate()
    } catch { try { $script:panel.Tag.aList.EndUpdate() } catch {}; Say "Map tab: $_" 'Yellow' }
}
function Map-Travel {
    $v = $script:panel.Tag.aList; if (-not $v.SelectedItems.Count) { Say 'Pick a system in the list first' 'Yellow'; return }
    if ($script:pl.state -in $Busy) { Say 'Something is already running: stop it first' 'Yellow'; return }
    $s = $v.SelectedItems[0].Tag
    if ($script:panel.Tag.aHow.SelectedIndex -eq 1) {
        Say "Straight-line travel isn't working yet (the game gives programs no way to add Cast Torches to a cast). Cast to $($s.name) yourself in the game: open the map, select it, F to lock the cast vector, E to add Torches, hold F." 'Yellow'; return
        if ((Sys-N ([string]$s.name)) -eq (Sys-N (Sys-Now))) { Say "You're already in $($s.name)" 'Yellow'; return }
        Say "Straight-line cast to $($s.name)$(if ($null -ne $s.distance_ly) { ' (' + ('{0:N1}' -f [double]$s.distance_ly) + ' ly)' }) pressed in the panel" 'Cyan'
        $script:wantTravel = @{ route = @(); direct = @{ name = [string]$s.name; id = [string]$s.id } }; return }
    if ($null -eq $s.stargate_jumps) { Say "No known stargate route to $($s.name): choose Straight line to cast there instead" 'Yellow'; return }
    $via = @(@($s.via) | Where-Object { $_ } | ForEach-Object { if ($_ -is [string]) { $_ } else { [string]$_.name } })
    $route = @($via + @([string]$s.name))
    Say "Travel to $($s.name) ($($route.Count) jump(s)) pressed in the panel" 'Cyan'
    $script:wantTravel = @{ route = $route; dest = $null }
}
# ---- PvE list and the dock list (reads only)
$script:pveList = @(); $script:dockList = @(); $script:pveAt = $null; $script:npcGrp = @{}; $script:plGrp = @{}
function Dock-List([switch]$Quiet) {
    try {
        $objs = Near-Objects
        $L = @($objs | Where-Object { $_ -and ([string]$_.group_name -match 'Modular|Assembly|Station|Docking' -or [string]$_.category_name -eq 'Structure') -and -not (Is-Site $_) })
        # friendly ships (your tribe, pilots and tribes set friendly, your own) always count, whatever the PvP list's Show friendlies says
        $have = @{}; foreach ($o in $L) { $have[[string]$o.ball_id] = 1 }
        $rs = Read-One 'list_ships' @{ distance = 1e9 }
        if ($rs.ok) { foreach ($x in @(@($rs.data)[0].ships)) { if (-not $x -or $x.npc -or $have.ContainsKey([string]$x.ball_id)) { continue }; if ((Stand-Of $x).s -ne 'friendly') { continue }
            $L += [pscustomobject]@{ ball_id = [string]$x.ball_id; name = $(if ($x.name) { [string]$x.name } else { [string]$x.type_name }); type_name = [string]$x.type_name; owner_name = [string]$x.pilot_name; distance = [double]$x.distance; group_name = 'Ship'; category_name = 'Ship' } } }
        $script:dockList = @($L | Sort-Object { [double]$_.distance } | Select-Object -First 30)
        $c = $script:panel.Tag.mDockC; $c.Items.Clear()
        foreach ($o in $script:dockList) { $nm = if ($o.name) { $o.name } else { $o.type_name }; [void]$c.Items.Add("$nm$(if ($o.owner_name -and $o.owner_name -ne $script:char) { ' (' + $o.owner_name + ')' }) - $(Panel-Dist $o.distance)") }
        if ($script:dockList.Count) { $c.SelectedIndex = 0 }
        if (-not $Quiet) { Say "Assemblies nearby: $($script:dockList.Count)" 'DarkGray' }
    } catch { Say "Dock list: $_" 'Yellow' }
}
function Pve-List {
    try {
        $P = $script:panel.Tag; $objs = Near-Objects; $script:pveAt = Get-Date
        $all = @(); $rs = Read-One 'list_ships' @{}; if ($rs.ok) { $all = @(@(@($rs.data)[0].ships) | Where-Object { $_ }) }; $ships = @($all | Where-Object { $_.npc })
        $L = @()
        foreach ($s in $ships) { $L += [pscustomobject]@{ name = [string]$s.name; kind = 'NPC ship'; distance = [double]$s.distance; ball_id = [string]$s.ball_id; hot = [bool]($s.attacking_me -or $s.targeting_me) } }
        foreach ($o in $objs) {
            if (-not $o -or (Is-Site $o) -or [string]$o.group_name -eq 'Wreck, Ruin & Debris') { continue }
            $g = "$($o.group_name) $($o.type_name) $($o.category_name)"
            $k = if ($g -match 'Wreck') { 'Wreck' } elseif ($g -match 'Container|Cargo|Loot|Can\b|Jetsam') { 'Container' } else { '' }
            if ($k) { $L += [pscustomobject]@{ name = [string]$(if ($o.name) { $o.name } else { $o.type_name }); kind = $k; distance = [double]$o.distance; ball_id = [string]$o.ball_id; item_id = [string]$o.item_id; hot = $false } }
        }
        # names, types and bearings as the HUD labels them (the overview): an NPC ship's name, and the heading to match the strip at the top of the screen
        $ov = @{}; $ro = Read-One 'list_overview' @{ limit = 300; ships_first = $true }; if ($ro.ok) { foreach ($o in @(@($ro.data)[0].objects)) { if ($o) { $ov[[string]$o.ball_id] = $o } } }
        foreach ($x in $L) { $o = $ov[$x.ball_id]; if ($o) {
            if (-not $x.name) { $x.name = $(if ($o.name) { [string]$o.name } else { [string]$o.type_name }) } elseif ($x.kind -eq 'NPC ship' -and $o.type_name -and $x.name -notmatch [regex]::Escape([string]$o.type_name)) { $x.name = "$($x.name) ($($o.type_name))" }
            $x | Add-Member -NotePropertyName az -NotePropertyValue $o.azimuth -Force; $x | Add-Member -NotePropertyName el -NotePropertyValue $o.elevation -Force } }
        # list_ships has only the ships your client has drawn (loaded) so far; the overview labels ships further out too. Learn which
        # overview groups are NPCs (from ships list_ships marks npc) and which are players' hulls, then add the NPCs the overview
        # has that list_ships doesn't: marked "not loaded yet" (lock and fire need them loaded: fly or cast closer)
        $seen = @{}; foreach ($s in $all) { $b = [string]$s.ball_id; $seen[$b] = 1; $o = $ov[$b]; if ($o -and $o.group_name) { if ($s.npc) { $script:npcGrp[[string]$o.group_name] = 1 } else { $script:plGrp[[string]$o.group_name] = 1 } } }
        if ($ro.ok) { $oa = @(@(@($ro.data)[0].objects) | Where-Object { $_ }); $nsh = 0; try { $nsh = [int]@($ro.data)[0].ships } catch {}
            for ($i = 0; $i -lt $oa.Count; $i++) { $o = $oa[$i]; $b = [string]$o.ball_id; if ($seen.ContainsKey($b)) { continue }; $g = [string]$o.group_name
                $isN = $script:npcGrp.ContainsKey($g); $isShip = $i -lt $nsh
                if (-not $isN -and (-not $isShip -or $script:plGrp.ContainsKey($g))) { continue }
                $L += [pscustomobject]@{ name = "$(if ($o.name) { [string]$o.name } else { [string]$o.type_name }) - not loaded yet"; kind = $(if ($isN) { 'NPC ship' } else { 'Ship ?' }); distance = [double]$o.distance; ball_id = $b; hot = $false; far = $true; az = $o.azimuth; el = $o.elevation } } }
        # what the game listed, for checking when the list looks wrong (overwritten each refresh, in the EFP Link folder)
        try { ConvertTo-Json -Depth 8 -Compress -InputObject ([ordered]@{ when = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); list_ships = $rs; list_overview = $ro; npc_groups = @($script:npcGrp.Keys); player_groups = @($script:plGrp.Keys) }) | Set-Content -LiteralPath (Join-Path $dl 'efp_pve_dump.json') -Encoding UTF8 } catch {}
        $script:pveList = @($L | Sort-Object distance)
        $v = $P.eList; $v.BeginUpdate(); $v.Items.Clear()
        foreach ($x in $script:pveList) { $it = New-Object System.Windows.Forms.ListViewItem($(if ($x.name) { $x.name } else { '(no name)' })); [void]$it.SubItems.Add($x.kind + $(if ($x.hot) { ' !' })); [void]$it.SubItems.Add((Panel-Dist $x.distance)); [void]$it.SubItems.Add($(if ($null -ne $x.az) { '{0:N0} / {1:N0}' -f [double]$x.az, [double]$x.el } else { '' }))
            if ($x.kind -eq 'NPC ship' -or $x.kind -eq 'Ship ?') { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($(if ($x.hot) { '#ff6b61' } elseif ($x.far) { '#b9906a' } else { '#ffb86b' })) }; Mark-Paint $it $x; [void]$v.Items.Add($it) }
        $v.EndUpdate()
        $nN = @($script:pveList | Where-Object { $_.kind -eq 'NPC ship' -or $_.kind -eq 'Ship ?' }).Count; $nF = @($script:pveList | Where-Object { $_.far }).Count; $nL = $script:pveList.Count - $nN
        $P.eInfo.Text = "NPC ships: $nN$(if ($nF) { " ($nF not loaded yet: fly or cast closer to lock them)" })$(if (@($script:pveList | Where-Object { $_.hot }).Count) { ' (some are targeting you: !)' }) - wrecks and containers: $nL. Loot all flies alongside and takes everything into your cargo. Salvaging wrecks isn't offered to programs yet."
    } catch { try { $script:panel.Tag.eList.EndUpdate() } catch {}; Say "PvE list: $_" 'Yellow' }
}
function Pve-Sel { $v = $script:panel.Tag.eList; if (-not $v.SelectedItems.Count) { Say 'Pick something in the list first' 'Yellow'; return $null }; return @($script:pveList)[$v.SelectedIndices[0]] }
# which way something is, from your ship's nose (the game's own reading), for the PvE tab
function Pve-Where($o = $null, $lab = $null) {
    if (-not $o) { $o = Pve-Sel }; if (-not $o) { return }; if (-not $lab) { $lab = $script:panel.Tag.eWhere }
    $g = Read-One 'get_direction' @{ ball_id = [string]$o.ball_id }
    if (-not $g.ok) { $lab.Text = "Can't read where it is: $(Ind-Err $g)"; return }
    $d = @($g.data)[0]
    $a = 0.0; $rt = 0.0; $up = 0.0; try { $a = [double]$d.ahead; $rt = [double]$d.right; $up = [double]$d.up } catch {}
    $yaw = [math]::Round([math]::Atan2($rt, $a) * 180 / [math]::PI); $pit = [math]::Round([math]::Asin([math]::Max(-1, [math]::Min(1, $up))) * 180 / [math]::PI)
    $off = $null; try { $off = [math]::Round([double]$d.angle_off_nose) } catch {}
    $t = "$($o.name): $(if ([math]::Abs($yaw) -le 2 -and [math]::Abs($pit) -le 2) { 'dead ahead' } else { "$(if ($yaw -ge 0) { "$yaw deg right" } else { "$(-$yaw) deg left" }), $(if ($pit -ge 0) { "$pit deg up" } else { "$(-$pit) deg down" })" })$(if ($a -lt 0) { ' (behind you)' })$(if ($null -ne $off) { ", $off deg off your nose" }), $(Panel-Dist $d.distance)"
    $ro = Read-One 'list_overview' @{ ball_id = [string]$o.ball_id }; try { $ob = @(@($ro.data)[0].objects)[0]; if ($ob -and $null -ne $ob.azimuth) { $t += ". Heading $([math]::Round([double]$ob.azimuth)) deg, elevation $([math]::Round([double]$ob.elevation)) deg (the strip at the top of your screen)" } } catch {}
    $lab.Text = $t
}
# ---- paint targets: mark anything in the PvE or rock list Red, Yellow or Green, with a note, to remember what you've
# checked. Kept on this PC only (efp_marks.json in the EFP Link folder), by the object's item id (its ball id when it has none).
$script:marks = $null
function Marks-Get { if ($null -eq $script:marks) { $script:marks = @{}; $f = Join-Path $dl 'efp_marks.json'; try { if (Test-Path $f) { $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $script:marks[$p.Name] = $p.Value } } } catch {} }; return $script:marks }
function Marks-Save { try { $o = [ordered]@{}; foreach ($k in (Marks-Get).Keys) { $o[$k] = $script:marks[$k] }; ConvertTo-Json -InputObject $o -Depth 4 | Set-Content -LiteralPath (Join-Path $dl 'efp_marks.json') -Encoding UTF8 } catch {} }
function Mark-Key($x) { if ($x.item_id -and [string]$x.item_id -ne '0') { return [string]$x.item_id }; return [string]$x.ball_id }
function Mark-Paint($it, $x) {
    $m = (Marks-Get)[(Mark-Key $x)]; if (-not $m) { return }
    $bg = switch ([string]$m.color) { 'red' { '#4d1f1d' } 'yellow' { '#4a4218' } 'green' { '#1d4427' } default { $null } }
    if ($bg) { $it.BackColor = [System.Drawing.ColorTranslator]::FromHtml($bg) }
    if ($m.note) { $it.Text = "$($it.Text) - $($m.note)"; $it.ToolTipText = [string]$m.note }
}
function Mark-Set($x, $color, $lv) {
    if (-not $x) { Say 'Pick something in the list first' 'Yellow'; return }
    $mk = Marks-Get; $k = Mark-Key $x; $m = $mk[$k]
    if ($color -eq 'clear') { [void]$mk.Remove($k) }
    elseif ($color -eq 'note') {
        try { Add-Type -AssemblyName Microsoft.VisualBasic } catch {}
        $old = $(if ($m) { [string]$m.note } else { '' })
        $n = [Microsoft.VisualBasic.Interaction]::InputBox("A note for $($x.name) (empty to remove it):", 'EFP Link: note', $old)
        if ($m) { $m.note = $n } else { $mk[$k] = [pscustomobject]@{ color = ''; note = $n; name = [string]$x.name; sys = [string]$script:sysKey; at = (Get-Date).ToString('yyyy-MM-dd HH:mm') } }
        if (-not $mk[$k].color -and -not $mk[$k].note) { [void]$mk.Remove($k) } }
    else { if ($m) { $m.color = $color; $m.at = (Get-Date).ToString('yyyy-MM-dd HH:mm') } else { $mk[$k] = [pscustomobject]@{ color = $color; note = ''; name = [string]$x.name; sys = [string]$script:sysKey; at = (Get-Date).ToString('yyyy-MM-dd HH:mm') } } }
    Marks-Save
    # repaint that row now
    if ($lv -and $lv.SelectedItems.Count) { $it = $lv.SelectedItems[0]; $it.BackColor = $lv.BackColor; $it.ToolTipText = ''; $it.Text = ($it.Text -split ' - ', 2)[0]; Mark-Paint $it $x }
}
function Mark-Menu($lv, $getSel) {
    $cm = New-Object System.Windows.Forms.ContextMenuStrip
    foreach ($e in @(@('Red', 'red', '#ff8a80'), @('Yellow', 'yellow', '#ffe082'), @('Green', 'green', '#a5d6a7'), @('Note...', 'note', ''), @('Clear mark', 'clear', ''))) {
        $mi = New-Object System.Windows.Forms.ToolStripMenuItem($e[0]); if ($e[2]) { $mi.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($e[2]) }
        $mi.Tag = @{ c = $e[1]; lv = $lv; get = $getSel }
        $mi.add_Click({ param($s2) $t = $s2.Tag; Mark-Set (& $t.get) $t.c $t.lv }); [void]$cm.Items.Add($mi) }
    $cm.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1b2530'); $cm.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#dfe7ef')
    $lv.ContextMenuStrip = $cm; $lv.ShowItemToolTips = $true
}
# ---- Mining tab rock list
$script:rockList = @(); $script:mInfoHold = [datetime]::MinValue; $script:autoAt = @{}
function Rock-Sel { $v = $script:panel.Tag.mRocks; if (-not $v.SelectedItems.Count) { return $null }; $i = $v.SelectedIndices[0]; if ($i -lt @($script:rockList).Count) { return @($script:rockList)[$i] }; return $null }
function Rock-Load {
    $P = $script:panel.Tag; $P.mInfo.Text = 'Looking for rocks...'; Panel-Pump
    $n = Read-One 'list_nearby' @{ category_ids = @(25); distance = 1e13 }
    if (-not $n.ok) { $P.mInfo.Text = "The game didn't list rocks: $(Ind-Err $n)"; return }
    $L = @(@($n.data)[0].objects | Where-Object { $_ -and [string]$_.group_name -eq 'Asteroid' })
    # rifts (Rough Old Fissure and the like: group Rift) as the HUD labels them, once resolved
    $rf = Read-One 'list_overview' @{ query = 'Rift'; limit = 50 }; if ($rf.ok) { foreach ($o in @(@($rf.data)[0].objects)) { if ($o -and [string]$o.group_name -eq 'Rift' -and -not ($L | Where-Object { [string]$_.ball_id -eq [string]$o.ball_id })) { $L += [pscustomobject]@{ ball_id = [string]$o.ball_id; item_id = [string]$o.item_id; name = [string]$o.type_name; type_name = 'Rift'; group_name = 'Rift'; distance = [double]$o.distance } } } }
    $L = @($L | Sort-Object { [double]$_.distance } | Select-Object -First 40)
    $ov = @{}; if ($L.Count) { $ro = Read-One 'list_overview' @{ ball_ids = @($L | ForEach-Object { [string]$_.ball_id }); limit = 40 }; if ($ro.ok) { foreach ($o in @(@($ro.data)[0].objects)) { if ($o) { $ov[[string]$o.ball_id] = $o } } } }
    $v = $P.mRocks; $v.BeginUpdate(); $v.Items.Clear(); $out = @()
    $na = 0
    foreach ($x in $L) {
        $ore = ''; if ([string]$x.group_name -ne 'Rift' -and [double]$x.distance -le 300000 -and $na -lt 10) { $na++; $ra = Read-One $RockRead @{ ball_id = [string]$x.ball_id }; try { $ms = @(@($ra.data)[0].materials | Where-Object { $_ }); if ($ms.Count) { $ore = (@($ms | Select-Object -First 2 | ForEach-Object { if ($_.name) { [string]$_.name } elseif ($_.type_name) { [string]$_.type_name } }) -join ', ') } } catch {} }
        $o = $ov[[string]$x.ball_id]; $nm = $(if ($x.name) { [string]$x.name } else { [string]$x.type_name })
        $r = [pscustomobject]@{ ball_id = [string]$x.ball_id; item_id = [string]$x.item_id; name = $nm; type_name = [string]$x.type_name; distance = [double]$x.distance; az = $(if ($o) { $o.azimuth }); el = $(if ($o) { $o.elevation }) }
        $out += $r
        $it = New-Object System.Windows.Forms.ListViewItem($nm); [void]$it.SubItems.Add($(if ($ore) { $ore } else { [string]$x.type_name })); [void]$it.SubItems.Add((Panel-Dist $x.distance)); [void]$it.SubItems.Add($(if ($null -ne $r.az) { '{0:N0} / {1:N0}' -f [double]$r.az, [double]$r.el } else { '' })); Mark-Paint $it $r; [void]$v.Items.Add($it)
    }
    $v.EndUpdate(); $script:rockList = $out
    # the auto-mine rock picker follows the same list
    $script:amRocks = @($L | Select-Object -First 25); $c = $P.amRock; $c.Items.Clear(); [void]$c.Items.Add('Nearest asteroid (auto)'); foreach ($o in $script:amRocks) { [void]$c.Items.Add("$(if ($o.name) { $o.name } else { $o.type_name }) - $(Panel-Dist $o.distance)") }; $c.SelectedIndex = 0
    $script:mInfoHold = (Get-Date).AddSeconds(12); $nrf = @($out | Where-Object { $_.type_name -eq 'Rift' }).Count; $P.mInfo.Text = $(if ($out.Count) { "$($out.Count - $nrf) rocks$(if ($nrf) { " and $nrf rift$(if ($nrf -ne 1) { 's' })" }) found. Pick one: see which way it is, Approach to fly over, Mine this one to use it for auto-mine. Type shows the ores once you've scanned it." } else { 'No rocks in this system that the game shows yet: scan, or cast to a belt site first.' })
}
function Rock-Use {
    $o = Rock-Sel; if (-not $o) { Say 'Press Find rocks, then pick one' 'Yellow'; return }
    $c = $script:panel.Tag.amRock; $i = -1; for ($k = 0; $k -lt @($script:amRocks).Count; $k++) { if ([string]@($script:amRocks)[$k].ball_id -eq $o.ball_id) { $i = $k; break } }
    if ($i -lt 0) { $script:amRocks = @($script:amRocks) + @([pscustomobject]@{ ball_id = $o.ball_id; name = $o.name; type_name = $o.type_name; distance = $o.distance }); [void]$c.Items.Add("$($o.name) - $(Panel-Dist $o.distance)"); $i = @($script:amRocks).Count - 1 }
    $c.SelectedIndex = $i + 1
    Say "Auto-mine will use $($o.name). Approach it, press Mark this spot when you're there, set your hub, then Start" 'Cyan'
}
# ---- star colours for the website's star map: the spectral class of every system your map knows (M4, K3...), read one
# at a time from the game's map info (no travel needed), kept in efp_star_classes.json in the EFP Link folder and handed to the
# website (GET /stars) so it can colour each star
$script:stars = @{}; $script:starsN = 0; $script:starQ = New-Object System.Collections.ArrayList; $script:starNext = Get-Date; $script:starList = [datetime]::MinValue; $script:starDirty = 0
function Stars-Load { $f = Join-Path $dl 'efp_star_classes.json'; try { if (Test-Path $f) { $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $script:stars[$p.Name] = [string]$p.Value } } } catch {}; $script:starsN = @($script:stars.Values | Where-Object { $_ }).Count }
function Stars-Save { try { $o = [ordered]@{}; foreach ($k in ($script:stars.Keys | Sort-Object)) { $o[$k] = $script:stars[$k] }; ConvertTo-Json -InputObject $o -Compress | Set-Content -LiteralPath (Join-Path $dl 'efp_star_classes.json') -Encoding UTF8 } catch {}; $script:starDirty = 0 }
function Stars-Tick {
    $now = Get-Date
    if (($now - $script:starList).TotalMinutes -ge 30) { $script:starList = $now
        $r = Read-One 'list_known_systems' @{}; if ($r.ok) { foreach ($sy in @(@($r.data)[0].systems)) { $nm = [string]$sy.name; if ($nm -and -not $script:stars.ContainsKey($nm) -and $script:starQ -notcontains $nm) { [void]$script:starQ.Add($nm) } } }
        if ($script:starQ.Count) { Say "Reading star colours for $($script:starQ.Count) systems in the background (for the website's star map)" 'DarkGray' } }
    if (-not $script:starQ.Count -or $now -lt $script:starNext -or $script:pl.state -in @('reading', 'next')) { return }
    $script:starNext = $now.AddMilliseconds(300)
    $nm = [string]$script:starQ[0]; $script:starQ.RemoveAt(0)
    $cls = ''; $r = Read-One 'get_map_info' @{ system = $nm }
    if ($r.ok) { try { $b = @(@($r.data)[0].body | Where-Object { [string]$_.caption -match '^Spectral Class$' })[0]; if ($b) { $cls = ([string]$b.text).Trim() } } catch {} }
    $script:stars[$nm] = $cls; if ($cls) { $script:starsN++ }; $script:starDirty++
    if ($script:starDirty -ge 40 -or -not $script:starQ.Count) { Stars-Save }
}
Stars-Load
# ---- updates: at start and every 3 hours, ask evefrontierplanner.com which EFP Link build is live (without waiting on it).
# A newer one puts an Update button in the header: it downloads the new EFP Link, closes this one, swaps the file and starts
# the new one (a small helper does the swap once this window and its cmd have closed, so the running file isn't touched).
$script:updTask = $null; $script:updNext = Get-Date; $script:updVer = $null
function Upd-Tick {
    if ($script:updTask) {
        if (-not $script:updTask.IsCompleted) { return }
        $tk = $script:updTask; $script:updTask = $null
        if ($tk.IsFaulted -or $tk.IsCanceled) { return }
        try { $j = $tk.Result | ConvertFrom-Json; $nv = [string]$j.build
            if ($nv -and ([version]$nv -gt [version]$Build) -and $nv -ne $script:updVer) { $script:updVer = $nv; Say "EFP Link v$nv is out (you have v$Build): press Update at the top" 'Green'
                try { $b = $script:panel.Tag.upd; $b.Text = "Update to v$nv (restarts)"; $b.Visible = $true; $b.BringToFront() } catch {} } } catch {}
        return }
    if ((Get-Date) -lt $script:updNext) { return }
    $script:updNext = (Get-Date).AddHours(3)
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
    try { $wc = New-Object System.Net.WebClient; $wc.Headers.Add('Cache-Control', 'no-cache'); $script:updTask = $wc.DownloadStringTaskAsync([uri]($UpdVerUrl + '?t=' + [DateTime]::UtcNow.Ticks)) } catch { $script:updTask = $null }
}
function Upd-SigOk($bytes, $sigB64) {
    foreach ($pk in $UpdPubKeys) { if ($pk -notmatch '^[A-Za-z0-9+/=]{60,}$') { continue }
        try { $k = [System.Security.Cryptography.CngKey]::Import([Convert]::FromBase64String($pk), [System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
            $e = New-Object System.Security.Cryptography.ECDsaCng($k); $e.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha256
            if ($e.VerifyData($bytes, [Convert]::FromBase64String(([string]$sigB64).Trim()))) { return $true } } catch {} }
    return $false
}
function Upd-Now {
    if (-not $script:updVer) { return }
    if ($script:pl.state -in $Busy) { Say 'Something is running: stop it (or let it finish), then press Update' 'Yellow'; return }
    $nv = $script:updVer; Say "Downloading EFP Link v$nv..." 'Cyan'
    $tmp = Join-Path $env:TEMP 'efp-link-new.cmd'
    try { $wc = New-Object System.Net.WebClient; $wc.DownloadFile([uri]($UpdCmdUrl + '?t=' + [DateTime]::UtcNow.Ticks), $tmp) } catch { Say "The download failed: $($_.Exception.Message). Get it from evefrontierplanner.com instead" 'Yellow'; return }
    $txt = ''; try { $txt = [IO.File]::ReadAllText($tmp) } catch {}
    if (-not $txt.StartsWith('<# :') -or $txt -notmatch [regex]::Escape("`$Build = '$nv'")) { Say "The download didn't look like EFP Link v${nv}: not installed. Get it from evefrontierplanner.com instead" 'Yellow'; return }
    if ($UpdPubKey -match '^[A-Za-z0-9+/=]{60,}$') {
    $sg = ''; try { $wc2 = New-Object System.Net.WebClient; $sg = $wc2.DownloadString([uri]($UpdCmdUrl + '.sig?t=' + [DateTime]::UtcNow.Ticks)) } catch {}
    if (-not $sg) { Say "v$nv isn't signed yet (no signature on the website): not installed. Try Update again in a few minutes" 'Yellow'; return }
    if (-not (Upd-SigOk ([IO.File]::ReadAllBytes($tmp)) $sg)) { Say "The download's signature does NOT match: not installed. Don't use copies of EFP Link from anywhere else, and tell the planner's maker" 'Red'; try { Remove-Item -LiteralPath $tmp -Force } catch {}; return }
    Say "Signature checked: this is the real EFP Link v$nv" 'Green' }
    $dst = $env:EFP_SELF; if (-not $dst) { $dst = Join-Path $dl 'efp-link.cmd' }
    $ppid = 0; try { $ppid = [int](Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId } catch {}
    $hp = Join-Path $env:TEMP 'efp-link-update.ps1'
    $h = @"
`$ErrorActionPreference = 'SilentlyContinue'
foreach (`$i in @($PID, $ppid)) { if (`$i) { Wait-Process -Id `$i -Timeout 30 } }
Start-Sleep -Milliseconds 800
for (`$k = 0; `$k -lt 10; `$k++) { try { Copy-Item -LiteralPath '$($tmp -replace "'", "''")' -Destination '$($dst -replace "'", "''")' -Force -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 500 } }
Start-Process -FilePath '$($dst -replace "'", "''")'
"@
    try { Set-Content -LiteralPath $hp -Value $h -Encoding UTF8; Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$hp`"") -WindowStyle Hidden | Out-Null } catch { Say "Couldn't start the updater: $_" 'Yellow'; return }
    Say "Installing v$nv to $dst and restarting..." 'Green'
    $script:quit = $true
}
# ---- the open tab's lists keep themselves up to date (what you picked stays picked); nothing reloads while a list
# is dropped down or the mouse button is held
function Auto-Due($k, $sec) { $t = $script:autoAt[$k]; if ($t -and ((Get-Date) - $t).TotalSeconds -lt $sec) { return $false }; $script:autoAt[$k] = Get-Date; return $true }
function LV-Key($v, $list) { if ($v.SelectedItems.Count -and $v.SelectedIndices[0] -lt @($list).Count) { return [string]@($list)[$v.SelectedIndices[0]].ball_id }; return $null }
function LV-Pick($v, $list, $key) { if (-not $key) { return }; $L = @($list); for ($i = 0; $i -lt $L.Count -and $i -lt $v.Items.Count; $i++) { if ([string]$L[$i].ball_id -eq $key) { $v.Items[$i].Selected = $true; $v.Items[$i].Focused = $true; return } } }
function Combo-Key($c, $list, $off = 0) { $i = $c.SelectedIndex - $off; if ($i -ge 0 -and $i -lt @($list).Count) { return [string]@($list)[$i].ball_id }; return $null }
function Combo-Pick($c, $list, $key, $off = 0) { if (-not $key) { return }; $L = @($list); for ($i = 0; $i -lt $L.Count; $i++) { if ([string]$L[$i].ball_id -eq $key -and ($i + $off) -lt $c.Items.Count) { $c.SelectedIndex = $i + $off; return } } }
# ---- Auto-scoop (Mining tab): reel in loose ore piles within 2.5 km (take, through the Miner program).
# Auto-loot (PvE tab): take all from wrecks within 2.5 km, and from cans that are yours (loot, through the Courier program).
# Never other pilots' cans. Only what's already in reach: it doesn't fly anywhere. Each thing is tried once a minute at most.
# the last hub and mining spot you set come back when EFP Link starts again
try { $h0 = @(Spots-Get | Where-Object { $_.kind -eq 'hub' })[-1]; if ($h0) { $script:amHub = [ordered]@{ name = [string]$h0.name; ball = [string]$h0.ball; m = @($h0.m | ForEach-Object { [double]$_ }); sys = [string]$h0.sys } }
    $s0 = @(Spots-Get | Where-Object { $_.kind -eq 'mining' })[-1]; if ($s0) { $script:amSpot = [ordered]@{ m = @($s0.m | ForEach-Object { [double]$_ }); name = [string]$s0.name; sys = [string]$s0.sys } } } catch {}
$script:scoop = @{ mine = $false; pve = $false; tried = @{}; next = [datetime]::MinValue; got = 0 }
function Scoop-Set($k, $on) {
    $script:scoop[$k] = [bool]$on
    if ($on) { Say $(if ($k -eq 'mine') { 'Auto-scoop on: ore piles within 2.5 km are reeled in (Miner program)' } else { 'Auto-loot on: wrecks and your own cans within 2.5 km are emptied into your cargo (Courier program)' }) 'Cyan' }
    else { Say "$(if ($k -eq 'mine') { 'Auto-scoop' } else { 'Auto-loot' }) off" 'DarkGray' }
}
function Scoop-Off($k, $why) { $script:scoop[$k] = $false; try { $cb = $(if ($k -eq 'mine') { $script:panel.Tag.mScoop } else { $script:panel.Tag.eScoop }); $cb.Checked = $false } catch {}; Say $why 'Yellow' }
function Scoop-Cmd($c, $allow, $name, $params) {
    if ($allow -notcontains $name) { throw "refusing $name" }
    if (-not $c.proc -or $c.proc.HasExited) { Conn-Start $c }
    return Conn-Tool $c 'call_command' @{ name = $name; params = $params }
}
function Scoop-Tick {
    $sc = $script:scoop; if (-not ($sc.mine -or $sc.pve)) { return }
    $now = Get-Date; if ($now -lt $sc.next) { return }; $sc.next = $now.AddSeconds(3)
    foreach ($k in @($sc.tried.Keys)) { if ($sc.tried[$k] -lt $now) { $sc.tried.Remove($k) } }
    if ($sc.mine -and -not ($script:pl.mode -eq 'mine' -and $script:pl.state -in $Busy)) {   # an auto-mine run reels in its own ore
        $n = Read-One 'list_nearby' @{ distance = 2500; category_ids = @(25) }
        if ($n.ok) { $piles = @(@($n.data[0].objects) | Where-Object { $_ -and $_.category_name -eq 'Asteroid' -and $_.group_name -ne 'Asteroid' -and [double]$_.distance -lt 2500 -and -not $sc.tried.ContainsKey([string]$_.ball_id) } | Sort-Object { [double]$_.distance } | Select-Object -First 2)
            foreach ($o in $piles) { $sc.tried[[string]$o.ball_id] = $now.AddSeconds(60)
                $r = Scoop-Cmd $script:mc $MinerCmds 'take' @{ ball_id = [string]$o.ball_id }
                if ($r.ok) { $sc.got++; Say "Scooped $($o.type_name)" 'DarkGray' }
                else { $why = Cmd-Why $r; if ($why -match 'not allowed|not_allowed|unpaired|permission|scope') { Scoop-Off 'mine' 'Auto-scoop needs the Miner program paired: press Pair all'; return }
                    if ($why -match 'cargo|overload|full') { Scoop-Off 'mine' 'Auto-scoop stopped: your hold is full'; return } } } } }
    if ($sc.pve) {
        $v = Read-One 'list_overview' @{ lootable_only = $true; limit = 25 }
        if ($v.ok) { $mine = $script:myBalls
            $cans = @(@($v.data[0].objects) | Where-Object { $_ -and [double]$_.distance -lt 2500 -and -not $sc.tried.ContainsKey([string]$_.ball_id) -and (([string]$_.group_name + ' ' + [string]$_.type_name) -match 'Wreck' -or ($mine -and $mine.ContainsKey([string]$_.ball_id))) } | Select-Object -First 2)
            foreach ($o in $cans) { $sc.tried[[string]$o.ball_id] = $now.AddSeconds(60)
                $r = Scoop-Cmd $script:cc $CourierCmds 'loot' @{ ball_id = [string]$o.ball_id }
                $nm = $(if ($o.name) { [string]$o.name } else { [string]$o.type_name })
                if ($r.ok) { $d = @($r.data)[0]; $sc.got++; Say "Looted $nm" 'DarkGray'; if ($d.cargo_full) { Scoop-Off 'pve' 'Auto-loot stopped: your cargo is full'; return } }
                else { $why = Cmd-Why $r; if ($why -match 'not allowed|not_allowed|unpaired|permission|scope') { Scoop-Off 'pve' 'Auto-loot needs the Courier program paired: press Pair all'; return }
                    if ($why -match 'cargo_full') { Scoop-Off 'pve' 'Auto-loot stopped: your cargo is full'; return } } } } }
}
function Tabs-Auto {
    $P = $script:panel.Tag; if (-not $P -or -not $P.tabs.SelectedTab) { return }
    if ([System.Windows.Forms.Control]::MouseButtons -ne 'None') { return }
    foreach ($c in @($P.pTgt, $P.pWpn, $P.mDockC, $P.amRock, $P.amFleeTo, $P.yEvA, $P.aHow)) { if ($c -and $c.DroppedDown) { return } }
    switch ([string]$P.tabs.SelectedTab.Text) {
        'PvE' { if ($script:pveAt -and (Auto-Due 'pve' 8)) { $k = LV-Key $P.eList $script:pveList; Pve-List; LV-Pick $P.eList $script:pveList $k } }
        'Mining' {
            if (Auto-Due 'rocks' 15) { $k = LV-Key $P.mRocks $script:rockList; $ka = Combo-Key $P.amRock $script:amRocks 1; $h = $script:mInfoHold; Rock-Load; $script:mInfoHold = $h; LV-Pick $P.mRocks $script:rockList $k; Combo-Pick $P.amRock $script:amRocks $ka 1 }
            if (Auto-Due 'dock' 30) { $k = Combo-Key $P.mDockC $script:dockList; Dock-List -Quiet; Combo-Pick $P.mDockC $script:dockList $k } }
        'System' { if ($script:sysAt -and $script:pl.state -notin $Busy -and (Auto-Due 'sys' 30)) {
            $v = $P.yList; $selT = $(if ($v.SelectedNode) { [string]$v.SelectedNode.Tag }); $open = @($v.Nodes | Where-Object { $_.IsExpanded } | ForEach-Object { ([string]$_.Text -split '   \(')[0] }); $top = $(if ($v.TopNode) { ([string]$v.TopNode.Text -split '   ')[0] })
            Sys-Load
            foreach ($n in $v.Nodes) { $lab = ([string]$n.Text -split '   \(')[0]; if ($open -contains $lab) { $n.Expand() } }
            foreach ($n in $v.Nodes) { foreach ($m in @($n) + @($n.Nodes)) { if ($selT -and [string]$m.Tag -eq $selT) { $v.SelectedNode = $m } ; if ($top -and ([string]$m.Text -split '   ')[0] -eq $top) { try { $v.TopNode = $m } catch {} } } } } }
        'Map' { if ($script:mapAt -and $script:pl.state -notin $Busy -and (Auto-Due 'map' 60)) { $v = $P.aList; $sel = $(if ($v.SelectedItems.Count) { [string]$v.SelectedItems[0].Text }); Map-Load $script:mapQ; if ($sel) { foreach ($it in $v.Items) { if ([string]$it.Text -eq $sel) { $it.Selected = $true; break } } } } }
        'PvP' { if ((Auto-Due 'pvphp' 2)) { Pvp-Detail }
            if (-not $script:cb -and (Auto-Due 'pvp' 5)) { $k = Combo-Key $P.pTgt $script:cbShips; $w = $P.pWpn.SelectedIndex; $wn = $P.pWpn.Items.Count; Cb-Load; Combo-Pick $P.pTgt $script:cbShips $k; if ($w -ge 0 -and $P.pWpn.Items.Count -eq $wn) { $P.pWpn.SelectedIndex = $w } } }
    }
}
# Approach: cast most of the way if it is far (a hop in this system), then fly the last stretch alongside
function Pve-Approach($o) {
    if ($script:pl.state -in $Busy) { Say 'Something is already running: stop it first' 'Yellow'; return }
    $script:mn = $null; $script:dv = $null; $script:pl.mode = 'travel'
    if (-not (Pilot-Ready)) { Say "The pilot program isn't allowed yet: press Pair all and click Allow, then Approach again" 'Yellow'; return }
    $g = Read-One 'get_direction' @{ ball_id = [string]$o.ball_id }; if (-not $g.ok) { Say "Can't find $($o.name): $(Ind-Err $g)" 'Yellow'; return }
    $d = @($g.data)[0]; $v = @($d.direction | ForEach-Object { [double]$_ }); $cd = 0.0; try { $cd = [double]$d.centre_distance } catch {}; if (-not $cd) { $cd = [double]$o.distance }
    if ($cd -gt 150000 -and $v.Count -eq 3) {
        $ss = Read-One 'get_ship_state' @{}; $pos = $null; try { $pos = @($ss.data[0].position | ForEach-Object { [double]$_ }) } catch {}
        if ($pos -and $pos.Count -eq 3) { $k = $cd - 20000; $pt = @(($pos[0] + $v[0] * $k), ($pos[1] + $v[1] * $k), ($pos[2] + $v[2] * $k))
            Say "Approach $($o.name): casting to 20 km short of it" 'Cyan'; $script:apprNext = $o
            $script:wantTravel = @{ route = @(); dest = @{ m = $pt; name = "near $($o.name)"; sys = (Sys-Now) } }; return } }
    $r = Pilot-Cmd 'fly_to' @{ ball_id = [string]$o.ball_id; distance = 2000; go_around = $true }
    if ($r.ok) { Say "Flying to $($o.name) (stops 2 km off, goes round what's in the way)" 'Cyan' } else { Say "Couldn't fly to $($o.name): $(Cmd-Why $r)" 'Yellow' }
}
# ---- Fleet and Chat. Fleet goes through 'EFP Planner Fleet' (observe, fleet, nav), paired the first time you open its tab.
$FleetProgram = 'EFP Planner Fleet'; $FleetScopes = 'observe,fleet,nav'
$FleetCmds = @('get_fleet', 'list_fleet_broadcasts', 'fleet_broadcast', 'warp_to_member', 'regroup_fleet', 'leave_fleet')   # the only things it may ever send
$script:fc = New-Conn $FleetProgram; $script:fleetAt = $null; $script:fleetPairAt = [datetime]::MinValue; $script:chatAt = $null
function Fleet-Call($name, $params) {
    if ($FleetCmds -notcontains $name) { return [ordered]@{ ok = $false; error = @{ message = "refusing $name" }; data = @() } }
    $r = $null
    try { if (-not $script:fc.proc -or $script:fc.proc.HasExited) { Conn-Start $script:fc }; $r = Conn-Tool $script:fc 'call_command' @{ name = $name; params = $params } } catch { $r = [ordered]@{ ok = $false; error = @{ message = "$_" }; data = @() } }
    if (-not $r.ok) { $e = Ind-Err $r
        if ($e -match 'not_paired|scope_denied|not paired|NotPaired|unknown program|no answer') {
            if (((Get-Date) - $script:fleetPairAt).TotalMinutes -ge 3) { $script:fleetPairAt = Get-Date; Conn-Stop $script:fc
                try { Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$FleetProgram`"", '--scopes', $FleetScopes) -WindowStyle Hidden | Out-Null } catch {}
                Say "In the game, a window asks to allow '$FleetProgram' (observe, fleet, nav): click Allow, then press Refresh." 'Yellow' }
            try { $script:panel.Tag.fInfo.Text = "Allow '$FleetProgram' in the game, then press Refresh." } catch {} } }
    return $r
}
function Fleet-Do($name, $params, $what) {
    $r = Fleet-Call $name $params
    if ($r.ok) { Say "Fleet: $what done" 'Green' } else { $e = Ind-Err $r; if ($e -notmatch 'not_paired|scope_denied|not paired|NotPaired') { Say "Fleet: $what refused: $e" 'Yellow' } }
    Fleet-Load
}
function Fleet-Load {
    try {
        $P = $script:panel.Tag; $script:fleetAt = Get-Date
        $r = Fleet-Call 'get_fleet' @{}; if (-not $r.ok) { return }
        $f = @($r.data)[0]; $v = $P.fList; $v.BeginUpdate(); $v.Items.Clear()
        if (-not $f.fleet_id -and -not $f.id) { $P.fInfo.Text = $(if ($f.invitation -or $f.invite_pending) { 'Not in a fleet - an invitation is waiting in the game' } else { 'Not in a fleet' }) }
        else { $ms = @($f.members | Where-Object { $_ }); $P.fInfo.Text = "Fleet: $($ms.Count) member(s)$(if ($f.takes_fleet_warp -eq $false) { ' - you do not take fleet warps' })"
            foreach ($m in $ms) { $it = New-Object System.Windows.Forms.ListViewItem([string]$m.name); [void]$it.SubItems.Add([string]$m.role); [void]$it.SubItems.Add($(if ([string]$m.character_id -eq [string]$f.boss_id) { 'boss' } elseif ($m.name -eq $script:char) { 'you' } else { '' })); $it.Tag = [string]$m.character_id; [void]$v.Items.Add($it) } }
        $v.EndUpdate()
        $b = Fleet-Call 'list_fleet_broadcasts' @{}
        if ($b.ok) { $bs = @(@($b.data)[0].broadcasts | Where-Object { $_ } | Select-Object -First 30)
            $P.fLog.Text = $(if ($bs.Count) { ($bs | ForEach-Object { "$(([DateTimeOffset]::FromUnixTimeSeconds([long][double]$_.time)).LocalDateTime.ToString('HH:mm')) $($_.sender): $(if ($_.line) { $_.line } else { $_.name })" }) -join "`r`n" } else { 'No broadcasts yet.' }) }
    } catch { try { $script:panel.Tag.fList.EndUpdate() } catch {}; Say "Fleet tab: $_" 'Yellow' }
}
function Chat-Load {
    try {
        $P = $script:panel.Tag; $script:chatAt = Get-Date
        $r = Read-One 'list_game_messages' @{ limit = 60 }
        if (-not $r.ok) { $P.cLog.Text = "The game didn't share its log: $(Ind-Err $r)"; return }
        $ms = @(@($r.data)[0].messages | Where-Object { $_ }); if (-not $ms.Count) { $ms = @(@($r.data) | Where-Object { $_ -and $_.text }) }
        [array]::Reverse($ms)
        $P.cLog.Text = $(if ($ms.Count) { ($ms | ForEach-Object { "$(try { ([DateTimeOffset]::FromUnixTimeSeconds([long][double]$_.time)).LocalDateTime.ToString('HH:mm') } catch { '' }) [$($_.kind)] $($_.text)" }) -join "`r`n" } else { 'Nothing in the log yet.' })
    } catch { Say "Chat tab: $_" 'Yellow' }
}
# ---- the tab order: drag a tab to move it; the order is kept for next time
$script:tabFile = Join-Path $env:LOCALAPPDATA 'EFP\panel-tabs.txt'
function Tabs-Paint {
    try { $sel = $script:panel.Tag.tabs.SelectedTab; foreach ($b in $script:panel.Tag.strip.Controls) { $on = $b.Tag -eq $sel
        $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml($(if ($on) { '#1f3b52' } else { '#141d26' })); $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($(if ($on) { '#ffffff' } else { '#b8c4d0' })) } } catch {}
}
function Tabs-Save { try { New-Item -ItemType Directory -Force -Path (Split-Path $script:tabFile) | Out-Null; Set-Content -LiteralPath $script:tabFile -Value (@($script:panel.Tag.strip.Controls | ForEach-Object { $_.Text }) -join ',') -Encoding ASCII } catch {} }
function Tabs-Restore {
    try { $st = $script:panel.Tag.strip
        if (Test-Path -LiteralPath $script:tabFile) { $order = (Get-Content -LiteralPath $script:tabFile -Raw).Trim().Split(','); $i = 0
            foreach ($n in $order) { $b = @($st.Controls | Where-Object { $_.Text -eq $n })[0]; if ($b) { $st.Controls.SetChildIndex($b, $i); $i++ } } }
        $first = $st.Controls[0]; if ($first) { $script:panel.Tag.tabs.SelectedTab = $first.Tag }; Tabs-Paint } catch {}
}
# ---- PvP alert: checks for other ships every 12 s while the alert is on (a short read of what's within the alert distance)
$script:pvpFastAt = [datetime]::MinValue
function Pvp-Alert($obj) {
    $P = $script:panel.Tag; $lim = [double]$P.pKm.Value * 1000
    foreach ($o in $obj) { $k = [string]$o.item_id; if ([double]$o.distance -le $lim -and -not $script:pvpWarned.ContainsKey($k)) { $script:pvpWarned[$k] = $true; Say "Ship near: $($o.name) ($($o.owner_name)) at $(Panel-Dist $o.distance)" 'Red'; try { $script:panel.Flash(); [System.Media.SystemSounds]::Exclamation.Play() } catch {} } }
    foreach ($k in @($script:pvpWarned.Keys)) { if (-not ($obj | Where-Object { [string]$_.item_id -eq $k -and [double]$_.distance -le $lim })) { $script:pvpWarned.Remove($k) } }
}
function Pvp-Fast {
    if (-not $script:panel -or $script:panel.IsDisposed) { return }
    $P = $script:panel.Tag; if (-not $P.pAlert.Checked) { return }
    if (((Get-Date) - $script:pvpFastAt).TotalSeconds -lt 12) { return }
    $script:pvpFastAt = Get-Date
    $lim = [double]$P.pKm.Value * 1000
    $r = Read-One 'list_nearby' @{ distance = [math]::Max(50000, $lim * 1.2) }
    if (-not $r.ok) { return }
    $obj = @(@($r.data)[0].objects | Where-Object { $_ -and $_.category_name -eq 'Ship' -and [string]$_.owner_name -ne [string]$script:char })
    Pvp-Alert $obj
}
# ---- PvP: who is around (pilot, ship, tribe, your standing), their health once locked, the hull's stats.
# Standings are EFP Link's own (the game has none to set): per pilot or per whole tribe, kept in efp_standings.json in
# Downloads; your own tribe is friendly by itself. A pilot's tribe is public on chain: the game's pilot id gives the
# character's on-chain address (Sui derives it from the id), and its identity holds the tribe id.
try { Add-Type -TypeDefinition @'
using System; using System.Text;
public static class EfpB2 {
    static readonly ulong[] IV = { 0x6a09e667f3bcc908UL, 0xbb67ae8584caa73bUL, 0x3c6ef372fe94f82bUL, 0xa54ff53a5f1d36f1UL, 0x510e527fade682d1UL, 0x9b05688c2b3e6c1fUL, 0x1f83d9abfb41bd6bUL, 0x5be0cd19137e2179UL };
    static readonly int[] S = {
        0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15, 14,10,4,8,9,15,13,6,1,12,0,2,11,7,5,3, 11,8,12,0,5,2,15,13,10,14,3,6,7,1,9,4,
        7,9,3,1,13,12,11,14,2,6,5,10,4,0,15,8, 9,0,5,7,2,4,10,15,14,1,11,12,6,8,3,13, 2,12,6,10,0,11,8,3,4,13,7,5,15,14,1,9,
        12,5,1,15,14,13,4,10,0,7,6,3,9,2,8,11, 13,11,7,14,12,1,3,9,5,0,15,4,8,6,2,10, 6,15,14,9,11,3,0,8,12,2,13,7,1,4,10,5,
        10,2,8,4,7,6,1,5,15,11,9,14,3,12,13,0, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15, 14,10,4,8,9,15,13,6,1,12,0,2,11,7,5,3 };
    static ulong R(ulong x, int n) { return (x >> n) | (x << (64 - n)); }
    static void G(ulong[] v, int a, int b, int c, int d, ulong x, ulong y) { unchecked {
        v[a] = v[a] + v[b] + x; v[d] = R(v[d] ^ v[a], 32); v[c] = v[c] + v[d]; v[b] = R(v[b] ^ v[c], 24);
        v[a] = v[a] + v[b] + y; v[d] = R(v[d] ^ v[a], 16); v[c] = v[c] + v[d]; v[b] = R(v[b] ^ v[c], 63); } }
    static ulong U64(byte[] b, int o) { ulong r = 0; for (int i = 7; i >= 0; i--) r = (r << 8) | b[o + i]; return r; }
    static void Compress(ulong[] h, byte[] blk, ulong t, bool last) { unchecked {
        ulong[] m = new ulong[16]; for (int i = 0; i < 16; i++) m[i] = U64(blk, i * 8);
        ulong[] v = new ulong[16]; for (int i = 0; i < 8; i++) { v[i] = h[i]; v[i + 8] = IV[i]; }
        v[12] ^= t; if (last) v[14] = ~v[14];
        for (int r = 0; r < 12; r++) { int s = r * 16;
            G(v, 0, 4, 8, 12, m[S[s + 0]], m[S[s + 1]]); G(v, 1, 5, 9, 13, m[S[s + 2]], m[S[s + 3]]); G(v, 2, 6, 10, 14, m[S[s + 4]], m[S[s + 5]]); G(v, 3, 7, 11, 15, m[S[s + 6]], m[S[s + 7]]);
            G(v, 0, 5, 10, 15, m[S[s + 8]], m[S[s + 9]]); G(v, 1, 6, 11, 12, m[S[s + 10]], m[S[s + 11]]); G(v, 2, 7, 8, 13, m[S[s + 12]], m[S[s + 13]]); G(v, 3, 4, 9, 14, m[S[s + 14]], m[S[s + 15]]); }
        for (int i = 0; i < 8; i++) h[i] ^= v[i] ^ v[i + 8]; } }
    public static byte[] Hash(byte[] data, int outLen) { unchecked {
        ulong[] h = (ulong[])IV.Clone(); h[0] ^= 0x01010000UL ^ (ulong)outLen;
        ulong t = 0; int off = 0; int n = data.Length; byte[] blk = new byte[128];
        while (n - off > 128) { Array.Copy(data, off, blk, 0, 128); t += 128; Compress(h, blk, t, false); off += 128; }
        Array.Clear(blk, 0, 128); int rem = n - off; Array.Copy(data, off, blk, 0, rem); t += (ulong)rem; Compress(h, blk, t, true);
        byte[] o = new byte[outLen]; for (int i = 0; i < outLen; i++) o[i] = (byte)(h[i >> 3] >> (8 * (i & 7))); return o; } }
    static byte[] Hex(string h) { h = h.StartsWith("0x") ? h.Substring(2) : h; h = h.PadLeft(64, '0'); byte[] b = new byte[32]; for (int i = 0; i < 32; i++) b[i] = Convert.ToByte(h.Substring(i * 2, 2), 16); return b; }
    static void Uleb(System.Collections.Generic.List<byte> o, int n) { do { byte x = (byte)(n & 0x7f); n >>= 7; if (n != 0) x |= 0x80; o.Add(x); } while (n != 0); }
    static void Str(System.Collections.Generic.List<byte> o, string s) { byte[] b = Encoding.UTF8.GetBytes(s); Uleb(o, b.Length); o.AddRange(b); }
    // Sui derived_object::derive_address(registry, core::entity_key::EntityKey { id, tenant })
    public static string Entity(ulong id, string tenant, string registry, string core) {
        var key = new System.Collections.Generic.List<byte>(); for (int i = 0; i < 8; i++) key.Add((byte)(id >> (8 * i))); Str(key, tenant);
        var typ = new System.Collections.Generic.List<byte>(); typ.Add(7); typ.AddRange(Hex("0x2")); Str(typ, "derived_object"); Str(typ, "DerivedObjectKey"); Uleb(typ, 1);
        typ.Add(7); typ.AddRange(Hex(core)); Str(typ, "entity_key"); Str(typ, "EntityKey"); Uleb(typ, 0);
        var d = new System.Collections.Generic.List<byte>(); d.Add(0xf0); d.AddRange(Hex(registry)); ulong kl = (ulong)key.Count; for (int i = 0; i < 8; i++) d.Add((byte)(kl >> (8 * i))); d.AddRange(key); d.AddRange(typ);
        byte[] hh = Hash(d.ToArray(), 32); var sb = new StringBuilder("0x"); foreach (byte x in hh) sb.Append(x.ToString("x2")); return sb.ToString(); }
}
'@ } catch { Say "Tribe lookups are off (couldn't build the helper: $_)" 'DarkGray' }
$WorldRegistry = '0x38c29224449f6ddac6ea6c0d0680ebb318c4c373daeb25d6847e9c366f0e2ac8'; $WorldCore = '0x69391a9f041505d76bca1377f013a71c3330512925a2ba8b66585cd459a63c68'; $WorldTenant = 'stillness'
$SuiGql = 'https://graphql.testnet.sui.io/graphql'; $WorldApi = 'https://world-api-stillness.live.pub.evefrontier.com'
$script:plTribe = @{}; $script:tribeNm = @{ '1000167' = 'Clonebank 86' }; $script:trTasks = @(); $script:trQ = New-Object System.Collections.ArrayList; $script:myTribe = $null; $script:stand = $null; $script:hullInfo = @{}
# CCP's public character search (the "Fenris" indexer dApps use): name -> in-game id, chain address
$FenrisUrl = 'https://sui-indexer.live.priv.evefrontier.com/graphql'
function Fenris-Search($q, $lim) {
    $q = ([string]$q).Trim(); if ($q.Length -lt 2 -or $q.StartsWith('0x')) { return @{ ok = $false; why = 'Type at least 2 letters of a name'; list = @() } }
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
    try { $body = ConvertTo-Json -Compress -InputObject @{ query = 'query($search:String!,$tenantId:String,$limit:Int){characters(search:$search,tenantId:$tenantId,limit:$limit){displayName characterId characterAddress itemId}}'; variables = @{ search = $q; tenantId = $WorldTenant; limit = [int]$lim } }
        $rq = [System.Net.HttpWebRequest]::Create($FenrisUrl); $rq.Method = 'POST'; $rq.ContentType = 'application/json'; $rq.Timeout = 7000; $rq.ReadWriteTimeout = 7000
        $b = [System.Text.Encoding]::UTF8.GetBytes($body); $rq.ContentLength = $b.Length; $st2 = $rq.GetRequestStream(); $st2.Write($b, 0, $b.Length); $st2.Close()
        $rs = $rq.GetResponse(); $sr = New-Object System.IO.StreamReader($rs.GetResponseStream()); $txt = $sr.ReadToEnd(); $sr.Close(); $rs.Close()
        $j = $txt | ConvertFrom-Json; if ($j.errors) { return @{ ok = $false; why = [string]@($j.errors)[0].message; list = @() } }
        $out = @(@($j.data.characters) | Where-Object { $_ -and $_.itemId } | ForEach-Object { [ordered]@{ name = [string]$_.displayName; id = [string]$_.itemId; address = [string]$_.characterAddress } })
        return @{ ok = $true; why = ''; list = $out } }
    catch { return @{ ok = $false; why = "The character search didn't answer ($($_.Exception.Message))"; list = @() } }
}
# PvP: find any pilot by name and set them (or their tribe) hostile / friendly before you meet them
function Pilot-Find {
    try { Add-Type -AssemblyName Microsoft.VisualBasic } catch {}
    $q = [Microsoft.VisualBasic.Interaction]::InputBox('Pilot name (or part of it):', 'EFP Link: find pilot', ''); if (-not $q -or -not $q.Trim()) { return }
    $hits = Fenris-Search $q 20; if (-not $hits.ok) { Say $hits.why 'Yellow'; return }
    if (-not @($hits.list).Count) { Say "No pilot found matching '$q'" 'Yellow'; return }
    foreach ($c in $hits.list) { Tribe-Want $c.id }
    $fm = New-Object System.Windows.Forms.Form; $fm.Text = "EFP Link: pilots matching '$q'"; $fm.Size = New-Object System.Drawing.Size(460, 360); $fm.StartPosition = 'CenterScreen'; $fm.TopMost = $true
    $fm.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#121a22'); $fm.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#dfe7ef')
    $lv2 = New-Object System.Windows.Forms.ListView; $lv2.View = 'Details'; $lv2.FullRowSelect = $true; $lv2.HideSelection = $false; $lv2.MultiSelect = $false; $lv2.Location = New-Object System.Drawing.Point(8, 8); $lv2.Size = New-Object System.Drawing.Size(428, 240); $lv2.Anchor = 'Top,Bottom,Left,Right'
    $lv2.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1b2530'); $lv2.ForeColor = $fm.ForeColor; foreach ($c2 in @(@('Pilot', 150), @('Tribe', 170), @('Standing', 90))) { [void]$lv2.Columns.Add($c2[0], $c2[1]) }
    $fm.Controls.Add($lv2); $fm.Tag = @{ list = @($hits.list); lv = $lv2 }
    $fill = { param($FF) $L = $FF.Tag.lv; $keep = $(if ($L.SelectedIndices.Count) { $L.SelectedIndices[0] } else { -1 }); $L.BeginUpdate(); $L.Items.Clear(); $st = Stand-Get
        foreach ($c in $FF.Tag.list) { $e = $script:plTribe[[string]$c.id]; $tn = $(if (-not $e) { 'looking up...' } elseif ($e.tid) { $(if ($script:tribeNm[$e.tid]) { $script:tribeNm[$e.tid] } else { "Tribe $($e.tid)" }) } else { '-' })
            $sv = $(if ($st.pilots[[string]$c.id] -and $st.pilots[[string]$c.id].s) { [string]$st.pilots[[string]$c.id].s } elseif ($e -and $e.tid -and $e.tid -eq (My-Tribe)) { 'friendly (tribe)' } elseif ($e -and $e.tid -and $st.tribes[$e.tid] -and $st.tribes[$e.tid].s) { "$($st.tribes[$e.tid].s) (tribe)" } else { '' })
            $it = New-Object System.Windows.Forms.ListViewItem($c.name); [void]$it.SubItems.Add($tn); [void]$it.SubItems.Add($sv)
            if ($sv -like 'hostile*') { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ff8a80') } elseif ($sv -like 'friendly*') { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#a5d6a7') }
            [void]$L.Items.Add($it) }
        if ($keep -ge 0 -and $keep -lt $L.Items.Count) { $L.Items[$keep].Selected = $true }; $L.EndUpdate() }
    $fm.Tag.fill = $fill; & $fill $fm
    $x0 = 8; foreach ($b2 in @(@('Hostile', 'pilot', 'hostile', '#5a1d1a'), @('Friendly', 'pilot', 'friendly', '#1d4a2a'), @('Clear', 'pilot', '', '#18232e'), @('Tribe hostile', 'tribe', 'hostile', '#5a1d1a'), @('Tribe friendly', 'tribe', 'friendly', '#1d4a2a'))) {
        $bt = New-Object System.Windows.Forms.Button; $bt.Text = $b2[0]; $bt.Location = New-Object System.Drawing.Point($x0, 258); $bt.Size = New-Object System.Drawing.Size(82, 26); $bt.Anchor = 'Bottom,Left'; $bt.FlatStyle = 'Flat'
        $bt.BackColor = [System.Drawing.ColorTranslator]::FromHtml($b2[3]); $bt.Tag = @{ sc = $b2[1]; s = $b2[2]; fm = $fm }; $x0 += 86
        $bt.add_Click({ param($s2) $t = $s2.Tag; $FF = $t.fm; $L = $FF.Tag.lv; if (-not $L.SelectedIndices.Count) { Say 'Pick a pilot in the list first' 'Yellow'; return }
            $c = $FF.Tag.list[$L.SelectedIndices[0]]; Stand-SetId $t.sc $t.s ([string]$c.id) ([string]$c.name); & $FF.Tag.fill $FF })
        $fm.Controls.Add($bt) }
    $nt = New-Object System.Windows.Forms.Label; $nt.Text = 'Standings set here are the same ones the PvP tab uses: EFP Link never locks or fires at a friendly.'; $nt.Location = New-Object System.Drawing.Point(8, 290); $nt.Size = New-Object System.Drawing.Size(428, 30); $nt.Anchor = 'Bottom,Left,Right'; $nt.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#8696a7'); $fm.Controls.Add($nt)
    $tm = New-Object System.Windows.Forms.Timer; $tm.Interval = 1000; $tm.Tag = $fm; $tm.add_Tick({ param($s3) try { Tribe-Tick; & $s3.Tag.Tag.fill $s3.Tag } catch {} }); $tm.Start()
    $fm.add_FormClosed({ try { $tm.Stop(); $tm.Dispose() } catch {} }.GetNewClosure())
    [void]$fm.Show()
}
# set a standing by pilot id (Find pilot by name; the PvP list uses Stand-Set on the ship you picked)
function Stand-SetId($scope, $s, $plid, $plname) {
    $st = Stand-Get
    if ($scope -eq 'pilot') { if ($s) { if ($st.pilots[$plid]) { $st.pilots[$plid].s = $s } else { $st.pilots[$plid] = [pscustomobject]@{ s = $s; name = $plname; note = '' } } }
        elseif ($st.pilots[$plid]) { $st.pilots[$plid].s = ''; if (-not $st.pilots[$plid].note) { [void]$st.pilots.Remove($plid) } }
        Say "${plname}: $(if ($s) { $s } else { 'cleared' })" 'Cyan' }
    else { $e = $script:plTribe[$plid]; $tid = $(if ($e) { $e.tid } else { $null }); if (-not $tid) { Say "${plname}'s tribe isn't known yet (it's looked up on chain): try again in a moment" 'Yellow'; return }
        if ($tid -eq (My-Tribe) -and $s -eq 'hostile') { Say "That's your own tribe" 'Yellow'; return }
        if ($s) { $st.tribes[$tid] = [pscustomobject]@{ s = $s; name = [string]$script:tribeNm[$tid] } } else { [void]$st.tribes.Remove($tid) }
        Say "Tribe $($script:tribeNm[$tid]): $(if ($s) { $s } else { 'cleared' })" 'Cyan' }
    Stand-Save; try { Pvp-Fill } catch {}
}
function Tribe-Want($plid) { $k = [string]$plid; if (-not $k -or $script:plTribe.ContainsKey($k) -or $script:trQ -contains $k) { return }; [void]$script:trQ.Add($k) }
function Tribe-Tick {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
    $left = @(); $changed = $false
    foreach ($tk in $script:trTasks) {
        if (-not $tk.task.IsCompleted) { $left += $tk; continue }
        $ok = -not ($tk.task.IsFaulted -or $tk.task.IsCanceled); $changed = $true
        if ($tk.kind -eq 'pilot') { $tid = $null
            if ($ok) { try { $j = $tk.task.Result | ConvertFrom-Json; foreach ($n in @($j.data.object.dynamicFields.nodes)) { $t = [string]$n.value.type.repr; if ($t -match '::identity::Identity>') { $idn = $(if ($n.value.json.inner) { $n.value.json.inner } else { $n.value.json }); $tid = [string]$idn.tribe_id } } } catch {} }
            $script:plTribe[$tk.id] = @{ tid = $tid; ok = $ok }
            if ($tid -and -not $script:tribeNm.ContainsKey($tid)) { $script:tribeNm[$tid] = "Tribe $tid"; try { $wc = New-Object System.Net.WebClient; $left += @{ kind = 'tribe'; id = $tid; task = $wc.DownloadStringTaskAsync([uri]("$WorldApi/v2/tribes/$tid")) } } catch {} } }
        elseif ($ok) { try { $j = $tk.task.Result | ConvertFrom-Json; if ($j.name) { $script:tribeNm[$tk.id] = "$($j.name)$(if ($j.nameShort) { " [$($j.nameShort)]" })" } } catch {} }
    }
    $script:trTasks = $left
    while ($script:trQ.Count -and @($script:trTasks).Count -lt 3) {
        $k = [string]$script:trQ[0]; $script:trQ.RemoveAt(0)
        try { $addr = [EfpB2]::Entity([uint64]$k, $WorldTenant, $WorldRegistry, $WorldCore)
            $body = ConvertTo-Json -Compress -InputObject @{ query = 'query($id:SuiAddress!){object(address:$id){dynamicFields(first:50){nodes{value{__typename ... on MoveValue{type{repr} json}}}}}}'; variables = @{ id = $addr } }
            $wc = New-Object System.Net.WebClient; $wc.Headers.Add('Content-Type', 'application/json')
            $script:trTasks = @($script:trTasks) + @(@{ kind = 'pilot'; id = $k; task = $wc.UploadStringTaskAsync([uri]$SuiGql, 'POST', $body) }) } catch { $script:plTribe[$k] = @{ tid = $null; ok = $false } }
    }
    if ($changed) { try { if ($script:panel.Tag.tabs.SelectedTab.Text -eq 'PvP') { Pvp-Fill } } catch {} }
}
function Stand-File { return (Join-Path $dl 'efp_standings.json') }
function Stand-Get { if ($null -eq $script:stand) { $script:stand = @{ pilots = @{}; tribes = @{} }; try { if (Test-Path (Stand-File)) { $j = Get-Content -LiteralPath (Stand-File) -Raw | ConvertFrom-Json; foreach ($q in @('pilots', 'tribes')) { if ($j.$q) { foreach ($p in $j.$q.PSObject.Properties) { $script:stand[$q][$p.Name] = $p.Value } } } } } catch {} }; return $script:stand }
function Stand-Save { try { $o = [ordered]@{ pilots = [ordered]@{}; tribes = [ordered]@{} }; foreach ($q in @('pilots', 'tribes')) { foreach ($k in $script:stand[$q].Keys) { $o[$q][$k] = $script:stand[$q][$k] } }; ConvertTo-Json -InputObject $o -Depth 5 | Set-Content -LiteralPath (Stand-File) -Encoding UTF8 } catch {} }
function My-Tribe { if ($null -eq $script:myTribe) { $r = Read-One 'get_tribe' @{}; $script:myTribe = ''; try { if ($r.ok) { $d = @($r.data)[0]; $script:myTribe = [string]$d.tribe_id; $script:tribeNm[$script:myTribe] = "$($d.name) [$($d.ticker)]" } } catch {} }; return $script:myTribe }
function Ship-Tribe($x) { if (-not $x.pilot_id) { return $null }; $e = $script:plTribe[[string]$x.pilot_id]; if ($e) { return $e.tid }; return $null }
function Stand-Of($x) {
    if ($script:myBalls -and $script:myBalls.ContainsKey([string]$x.ball_id)) { return @{ s = 'friendly'; why = 'yours' } }
    if ($x.npc) { return @{ s = 'npc'; why = 'NPC' } }
    $st = Stand-Get; $pk = [string]$x.pilot_id
    if ($pk -and $st.pilots[$pk] -and $st.pilots[$pk].s) { return @{ s = [string]$st.pilots[$pk].s; why = 'pilot' } }
    $tid = Ship-Tribe $x
    if ($tid) { if ($tid -eq (My-Tribe)) { return @{ s = 'friendly'; why = 'your tribe' } }; if ($st.tribes[$tid] -and $st.tribes[$tid].s) { return @{ s = [string]$st.tribes[$tid].s; why = 'tribe' } } }
    if ($x.iff -eq 'friendly') { return @{ s = 'friendly'; why = 'IFF' } }
    return @{ s = ''; why = '' }
}
function Pvp-Fill {
    $P = $script:panel.Tag; $v = $P.pList; $sel = $(if ($v.SelectedItems.Count -and $v.SelectedIndices[0] -lt @($script:cbShips).Count) { [string]@($script:cbShips)[$v.SelectedIndices[0]].ball_id })
    $null = My-Tribe
    # your own ships and assemblies (the game withholds other players' owners, but lists what's yours)
    $script:myBalls = @{}; $mn = Read-One 'list_nearby' @{ mine = $true; distance = 1e13 }; try { foreach ($o in @(@($mn.data)[0].objects)) { if ($o) { $script:myBalls[[string]$o.ball_id] = $true } } } catch {}
    $v.BeginUpdate(); $v.Items.Clear()
    foreach ($x in @($script:cbShips)) {
        if ($x.pilot_id -and -not $x.npc) { Tribe-Want $x.pilot_id }
        $tid = Ship-Tribe $x; $sd = Stand-Of $x
        $mine = $script:myBalls.ContainsKey([string]$x.ball_id)
        $tn = $(if ($x.npc) { '' } elseif ($mine -and -not $tid) { [string]$script:tribeNm[$script:myTribe] } elseif (-not $x.pilot_id) { '-' } elseif ($tid) { [string]$script:tribeNm[$tid] } elseif ($x.pilot_id -and -not $script:plTribe.ContainsKey([string]$x.pilot_id)) { '...' } else { '?' })
        $it = New-Object System.Windows.Forms.ListViewItem($(if ($x.pilot_name) { [string]$x.pilot_name } elseif ($x.npc) { 'NPC' } elseif ($mine) { "(yours) $($x.name)".Trim() } else { '(empty ship)' }))
        $tag = switch ($sd.s) { 'hostile' { '[H] ' } 'friendly' { $(if ($sd.why -eq 'your tribe' -or $sd.why -eq 'yours') { '[T] ' } else { '[F] ' }) } default { '' } }; $it.Text = $tag + $it.Text
        [void]$it.SubItems.Add([string]$x.type_name); [void]$it.SubItems.Add($tn)
        [void]$it.SubItems.Add((Panel-Dist $x.distance))
        $mvTxt = ''; $moving = $false; $mvOn = $true; try { $mvOn = $P.gMove.Checked } catch {}
        if ($mvOn -and $script:cbRate) { $rt = $script:cbRate[[string]$x.ball_id]; if ($null -ne $rt -and [math]::Abs($rt) -ge 20) { $moving = $true; $mvTxt = "$(if ($rt -lt 0) { 'in' } else { 'out' }) $([math]::Round([math]::Abs($rt)))" } }
        [void]$it.SubItems.Add($mvTxt)
        if ($moving) { $it.Font = New-Object System.Drawing.Font($v.Font, [System.Drawing.FontStyle]::Bold); if ($script:cbRate[[string]$x.ball_id] -lt 0 -and -not ($x.attacking_me -or $x.targeting_me) -and $sd.s -ne 'npc') { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ffd166') } }
        $bg = switch ($sd.s) { 'hostile' { '#4d1f1d' } 'friendly' { '#1d4427' } default { $null } }; if ($bg) { $it.BackColor = [System.Drawing.ColorTranslator]::FromHtml($bg) }
        if ($sd.s -eq 'npc') { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ffb86b') }
        if ($x.attacking_me -or $x.targeting_me) { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ff6b61'); $it.Text = $it.Text + $(if ($x.attacking_me) { ' (attacking!)' } else { ' (locked you)' }) }
        $pn = $(if ($x.pilot_id) { (Stand-Get).pilots[[string]$x.pilot_id] }); if ($pn -and $pn.note) { $it.ToolTipText = [string]$pn.note }
        [void]$v.Items.Add($it)
    }
    $v.EndUpdate()
    if ($sel) { $L = @($script:cbShips); for ($i = 0; $i -lt $L.Count; $i++) { if ([string]$L[$i].ball_id -eq $sel) { $v.Items[$i].Selected = $true; break } } }
}
function Pvp-Sel { $v = $script:panel.Tag.pList; if ($v.SelectedItems.Count -and $v.SelectedIndices[0] -lt @($script:cbShips).Count) { return @($script:cbShips)[$v.SelectedIndices[0]] }; return $null }
function Attr-Num($ai, $name) { $a = @($ai.attributes | Where-Object { [string]$_.name -eq $name })[0]; if (-not $a) { return $null }; $m = [regex]::Match([string]$a.value, '[-0-9.,]+'); if (-not $m.Success) { return $null }; return [double]($m.Value -replace ',', '') }
function Attr-Txt($ai, $name) { $a = @($ai.attributes | Where-Object { [string]$_.name -eq $name })[0]; if ($a) { return [string]$a.value }; return $null }
function Pvp-Detail {
    $P = $script:panel.Tag; $x = Pvp-Sel; if (-not $x) { return }
    $tk = [string]$x.type_name; $ai = $script:hullInfo[$tk]
    if (-not $ai) { $r = Read-One 'show_info' @{ ball_id = [string]$x.ball_id }; if ($r.ok) { $ai = @($r.data)[0]; $script:hullInfo[$tk] = $ai } }
    $L1 = ''; $tg = Read-One 'list_targets' @{}
    if ($tg.ok) { $d = @($tg.data)[0]; $lk = @($d.locked | ForEach-Object { [string]$_ })
        if ($lk -contains [string]$x.ball_id) {
            $hh = $null; $hl = @($d.health); foreach ($h in $hl) { if ($h -and [string]$h.ball_id -eq [string]$x.ball_id) { $hh = $h } }
            if (-not $hh -and $hl.Count -eq $lk.Count) { $hh = $hl[[array]::IndexOf($lk, [string]$x.ball_id)] }
            if ($hh) { $parts = @(); foreach ($e in @(@('Shield', 'shield', 'Shield Capacity'), @('Armour', 'armor', 'Armor Hitpoints'), @('Hull', 'hull', 'HP'))) {
                    $f = $hh.($e[1]); if ($null -eq $f) { continue }; $mx = $(if ($ai) { Attr-Num $ai $e[2] }); $parts += "$($e[0]) $([math]::Round([double]$f * 100))%$(if ($mx) { " ($([math]::Round([double]$f * $mx))/$([math]::Round($mx)))" })" }
                $L1 = 'LOCKED: ' + ($parts -join ', ') }
            else { $L1 = 'Locked (no health reading yet)' } }
        else { $L1 = 'Lock it (PvP Lock) to see its shield, armour and hull live.' } }
    $L2 = ''; if ($ai) { $bits = @(); foreach ($e in @(@('Shield Capacity', 'shield'), @('Armor Hitpoints', 'armour'), @('HP', 'hull'), @('Maximum Velocity', 'speed'), @('Maximum Targeting Range', 'lock range'), @('Range', 'weapon range'))) { $t = Attr-Txt $ai $e[0]; if ($t) { $bits += "$($e[1]) $t" } }; $L2 = "$tk (hull base, fittings aren't shown): " + ($bits -join ', ') }
    $sd = Stand-Of $x; $tid = Ship-Tribe $x
    $L0 = "$(if ($x.pilot_name) { $x.pilot_name } else { $tk })$(if ($tid) { ' - ' + $script:tribeNm[$tid] })$(if ($sd.s -and $sd.s -ne 'npc') { " - $($sd.s) ($($sd.why))" })"
    $P.pDet.Text = $L0 + "`n" + $L1 + "`n" + $L2
}
function Stand-Set($scope, $s) {
    $x = Pvp-Sel; if (-not $x) { Say 'Pick a ship in the PvP list first' 'Yellow'; return }
    if ($x.npc -or -not $x.pilot_id) { Say 'Standings are for player pilots' 'Yellow'; return }
    $st = Stand-Get
    if ($scope -eq 'pilot') { $k = [string]$x.pilot_id
        if ($s -eq 'note') { try { Add-Type -AssemblyName Microsoft.VisualBasic } catch {}; $old = $(if ($st.pilots[$k]) { [string]$st.pilots[$k].note } else { '' }); $n = [Microsoft.VisualBasic.Interaction]::InputBox("A note for $($x.pilot_name):", 'EFP Link: note', $old)
            if ($st.pilots[$k]) { $st.pilots[$k].note = $n } else { $st.pilots[$k] = [pscustomobject]@{ s = ''; name = [string]$x.pilot_name; note = $n } } }
        elseif ($s -eq '') { if ($st.pilots[$k]) { $st.pilots[$k].s = ''; if (-not $st.pilots[$k].note) { [void]$st.pilots.Remove($k) } } }
        else { if ($st.pilots[$k]) { $st.pilots[$k].s = $s } else { $st.pilots[$k] = [pscustomobject]@{ s = $s; name = [string]$x.pilot_name; note = '' } } }
        Say "$($x.pilot_name): $(if ($s -eq 'note') { 'note saved' } elseif ($s) { $s } else { 'cleared' })" 'Cyan' }
    else { $tid = Ship-Tribe $x; if (-not $tid) { Say "$($x.pilot_name)'s tribe isn't known yet (it's looked up on chain): try again in a moment" 'Yellow'; return }
        if ($tid -eq (My-Tribe) -and $s -eq 'hostile') { Say "That's your own tribe" 'Yellow'; return }
        if ($s) { $st.tribes[$tid] = [pscustomobject]@{ s = $s; name = [string]$script:tribeNm[$tid] } } else { [void]$st.tribes.Remove($tid) }
        Say "Tribe $($script:tribeNm[$tid]): $(if ($s) { $s } else { 'cleared' })" 'Cyan' }
    Stand-Save; Pvp-Fill; Pvp-Detail
}
function Pvp-Menu($lv) {
    $cm = New-Object System.Windows.Forms.ContextMenuStrip
    foreach ($e in @(@('Hostile (this pilot)', 'pilot', 'hostile', '#ff8a80'), @('Friendly (this pilot)', 'pilot', 'friendly', '#a5d6a7'), @('Clear (this pilot)', 'pilot', '', ''), @('-'), @('Hostile (their whole tribe)', 'tribe', 'hostile', '#ff8a80'), @('Friendly (their whole tribe)', 'tribe', 'friendly', '#a5d6a7'), @('Clear (their tribe)', 'tribe', '', ''), @('-'), @('Note...', 'pilot', 'note', ''))) {
        if ($e[0] -eq '-') { [void]$cm.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)); continue }
        $mi = New-Object System.Windows.Forms.ToolStripMenuItem($e[0]); if ($e[3]) { $mi.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($e[3]) }; $mi.Tag = @{ sc = $e[1]; s = $e[2] }
        $mi.add_Click({ param($s2) $t = $s2.Tag; Stand-Set $t.sc $t.s }); [void]$cm.Items.Add($mi) }
    $cm.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1b2530'); $cm.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#dfe7ef')
    $lv.ContextMenuStrip = $cm; $lv.ShowItemToolTips = $true
}
# ---- Pair all: every program EFP Link uses, one after another (each opens the game's Allow window for you to click)
$script:pairQ = @(); $script:pairCur = $null
# is this program already allowed every command EFP Link sends through it? (asks the game with its own connection)
function Prog-Allowed($cn, $cmds) {
    try { $c = Get-Variable -Name $cn -Scope Script -ValueOnly; Conn-Stop $c; Conn-Start $c
        $r = Conn-Tool $c 'call_command' @{ name = 'available_commands'; params = @{} }
        if (-not $r.ok) { Conn-Stop $c; return $false }
        $have = @($r.data | ForEach-Object { $_.commands } | ForEach-Object { [string]$_.name })
        foreach ($x in $cmds) { if ($have -notcontains $x) { Conn-Stop $c; return $false } }
        return $true } catch { return $false }
}
function Pair-All {
    if ($script:pairQ.Count -or $script:pairCur) { Say 'Already pairing: click Allow in the game for each one' 'Yellow'; return }
    # every program EFP Link uses (add new ones here); the ones already allowed with everything they need are skipped
    $script:pairQ = @(@($PilotProgram, $PilotScopes, 'pc', $PilotCmds), @($CourierProgram, $CourierScopes, 'cc', $CourierCmds), @($MinerProgram, $MinerScopes, 'mc', $MinerCmds), @($IndProgram, $IndScopes, 'ic', $IndCmds), @($FleetProgram, $FleetScopes, 'fc', $FleetCmds), @($ShipProgram, $ShipScopes, 'hc', $ShipCmds), @($CombatProgram, $CombatScopes, 'kbc', $CombatCmds), @($MarkProgram, $MarkScopes, 'mkc', $MarkCmds))
    Say "Checking $($script:pairQ.Count) programs: only the ones not allowed yet will ask. In the game, click Allow on each window as it comes up." 'Cyan'
}
function Pair-Tick {
    if ($script:pairCur) {
        $pc = $script:pairCur
        if ($pc.proc -and -not $pc.proc.HasExited -and ((Get-Date) - $pc.at).TotalMinutes -lt 3) { return }
        $ok = $pc.proc -and $pc.proc.HasExited -and $pc.proc.ExitCode -eq 0
        if (-not ($pc.proc -and $pc.proc.HasExited)) { try { $pc.proc.Kill() } catch {} }
        Say "  $($pc.name): $(if ($ok) { 'allowed' } else { 'not allowed (skipped or timed out)' })" $(if ($ok) { 'Green' } else { 'Yellow' })
        foreach ($cn in @($script:hc, $script:cc, $script:kbc)) { try { if ($cn -and $cn.prog -eq $pc.name) { Conn-Stop $cn } } catch {} }
        $script:pairCur = $null
        try { $script:panel.Tag.pairAll.Text = $(if ($script:pairQ.Count) { "Pair ($($script:pairQ.Count))" } else { 'Pair all' }) } catch {}
        if (-not $script:pairQ.Count) { Say 'Pairing done' 'Cyan' }
        return }
    if (-not $script:pairQ.Count) { return }
    $n = $script:pairQ[0]; $script:pairQ = @($script:pairQ | Select-Object -Skip 1)
    if (Prog-Allowed $n[2] $n[3]) { Say "  $($n[0]): already allowed" 'Green'; try { $script:panel.Tag.pairAll.Text = $(if ($script:pairQ.Count) { "Pair ($($script:pairQ.Count))" } else { 'Pair all' }) } catch {}; if (-not $script:pairQ.Count) { Say 'Pairing done' 'Cyan' }; return }
    $pr = $null; try { $pr = Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$($n[0])`"", '--scopes', $n[1]) -WindowStyle Hidden -PassThru } catch {}
    $script:pairCur = @{ name = $n[0]; proc = $pr; at = Get-Date }
    try { $script:panel.Tag.pairAll.Text = "Pair ($($script:pairQ.Count + 1))" } catch {}
    Say "Allow '$($n[0])' ($($n[1] -replace ',', ', ')) in the game" 'Yellow'
}
# ---- show it in space: when you pick something in a list, a blinking line from your ship to it (and a cross on it) is
# drawn in the game, through 'EFP Planner Marker' (observe, ui), which may only draw and clear debug lines. The game
# draws them only while "Let programs draw debug lines" is ticked in Settings > GHOST PROTOCOL > Debug tools.
$MarkProgram = 'EFP Planner Marker'; $MarkScopes = 'observe,ui'
$MarkCmds = @('draw_line', 'clear_lines')   # the only things it may ever send
$script:mkc = New-Conn $MarkProgram; $script:mkPairAt = [datetime]::MinValue; $script:mkOn = $null; $script:mkOffSaid = $false; $script:mkNext = Get-Date
function Mk-Do($name, $params) {
    if ($MarkCmds -notcontains $name) { throw "refusing $name" }
    $r = $null
    try { if (-not $script:mkc.proc -or $script:mkc.proc.HasExited) { Conn-Start $script:mkc }; $r = Conn-Tool $script:mkc 'call_command' @{ name = $name; params = $params } } catch { $r = [ordered]@{ ok = $false; error = @{ message = "$_" }; data = @() } }
    if (-not $r.ok) { $e = Ind-Err $r
        if ($e -match 'debug_lines_off') { $script:mkOn = $null; if (-not $script:mkOffSaid) { $script:mkOffSaid = $true; Say "To see picked things marked in space: in the game, tick Settings > GHOST PROTOCOL > Debug tools > 'Let programs draw debug lines'" 'Yellow' } }
        elseif ($e -match 'not_paired|scope_denied|not paired|NotPaired|unknown program|no answer') { $script:mkOn = $null
            if (((Get-Date) - $script:mkPairAt).TotalMinutes -ge 3) { $script:mkPairAt = Get-Date; Conn-Stop $script:mkc
                try { Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$MarkProgram`"", '--scopes', $MarkScopes) -WindowStyle Hidden | Out-Null } catch {}
                Say "In the game, a window asks to allow '$MarkProgram' (observe, ui: it only draws lines): click Allow" 'Yellow' } } }
    return $r
}
# ---- EFP Link's own icon (the planner's planet): kept in the EFP Link folder for the panel, the tray and the desktop shortcut
function Efp-Icon { $ip = Join-Path $dl 'efp-link.ico'
    try { $b = [Convert]::FromBase64String($script:EfpIconB64); if (-not (Test-Path -LiteralPath $ip) -or (Get-Item -LiteralPath $ip).Length -ne $b.Length) { [IO.File]::WriteAllBytes($ip, $b) } } catch {}
    return $ip }
function Efp-IconObj($sz) { try { return New-Object System.Drawing.Icon((Efp-Icon), $sz, $sz) } catch { return [System.Drawing.SystemIcons]::Application } }
function Efp-ShortcutPath { return (Join-Path ([Environment]::GetFolderPath('Desktop')) 'EFP Link.lnk') }
# a desktop shortcut to this efp-link.cmd, with the icon (a .cmd file can't carry one of its own). Pin it to the taskbar or Start from there
function Efp-Shortcut {
    $me = $env:EFP_SELF; if (-not $me -or -not (Test-Path -LiteralPath $me)) { Say "Couldn't tell where efp-link.cmd is, so no shortcut was made" 'Yellow'; return $false }
    try { $ws = New-Object -ComObject WScript.Shell; $sc = $ws.CreateShortcut((Efp-ShortcutPath)); $sc.TargetPath = $me; $sc.WorkingDirectory = (Split-Path -Parent $me)
        $sc.IconLocation = (Efp-Icon) + ',0'; $sc.Description = 'EFP Link: keeps EVE Frontier Planner up to date while you play'; $sc.Save()
        Say "Made the EFP Link shortcut on your desktop (right-click it to pin it to the taskbar or Start)" 'Green'; return $true
    } catch { Say "Couldn't make the shortcut: $_" 'Yellow'; return $false } }
$script:EfpIconB64 = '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Dv8XEQ7/FxEO/xcRDv8XEQ7/FxEO/xcRDf8WEQ3/FhAN/xYQDf8WEA3/FRAN/xUQDP8VDwz/FA8M/xQPDP8UDwz/Ew4L/xMOC/8TDgv/Eg0L/xENCv8RDQr/EAwK/xAMCf8PDAn/DwsJ/w4LCP8NCgj7DgoI/wwIB7MAAAAAEg0NOBUPDP4VEAz9FRAN/xYQDf8WEA3/FhEN/xcRDf8XEQ7/FxEO/xcRDv8XEQ7/GBIO/xgSDv8YEg7/GBIO/xgSDv8YEg7/GBIO/xgSDv8YEg7/FxEO/xgRDv8XEQ7/FxEO/xcRDf8WEQ3/FhAN/xYQDf8WEA3/FRAN/xUQDP8UDwz/FA8M/xQPDP8TDgv/Ew4L/xIOC/8SDQr/EQ0K/xEMCv8QDAn/EAwJ/w8LCf8OCwj/DgoI/Q0KCP0NCQk3FQ8LlxcRDf8WEA38FhEN/xcRDf8XEQ3/FxEO/xgRDv8YEg7/GBIO/xgSDv8ZEg7/GBIP/xkSD/8ZEg//GRIP/xkTD/8ZEg//GRIP/xkSD/8YEg//GBIP/xgSD/8YEg7/GBIO/xgSDv8XEQ7/FxEO/xcRDv8WEQ3/FhAN/xYQDf8VEA3/FQ8M/xQPDP8UDwz/FA8L/xMOC/8SDgv/Eg0L/xENCv8RDQr/EAwK/xAMCf8PCwn/DgsI/A4LCP8NCgiXFRAN1xcRDf8WEQ3+FxEO/xcRDv8YEg7/GBIO/xgSDv8ZEg//GRIP/xkSD/8ZEw//GRMP/xkTD/8aEw//GhMP/xoTD/8aEw//GhMP/xoTD/8ZEw//GRMP/xkTD/8ZEg//GRIP/xgSDv8YEg7/GBIO/xgRDv8XEQ7/FxEO/xcRDf8WEA3/FhAN/xUQDP8VDwz/FA8M/xQPDP8TDgv/Eg4L/xINCv8RDQr/EQ0K/xAMCv8QDAn/DwsJ/Q8LCf8OCgjXFhAN9RcRDv8XEQ7/GBIO/xgSDv8ZEg//GBIO/xkSD/8aEw//GhMP/xoTD/8aEw//GhMQ/xoTEP8bFBD/GxQQ/xsUEP8bFBD/GhQQ/xoTEP8aExD/GhQR/xoUEf8ZFBL/GRQS/xkUEf8YExD/GBIP/xgSDv8YEg7/GBIO/xcRDv8XEQ7/FhEN/xYQDf8VEA3/FRAM/xQPDP8UDwz/Ew4M/xQPDP8SDQv/EQ0K/xENCv8QDAr/EAwJ/w8LCf8OCgj1FxEO/hgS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9/9KsPT/RK3z/z2q9P85pvL/NqDr/zKT2f8ucaP/K0NU/y8wMv8wKyr/Nikj/zwqJP8+Kyb/PSkl/zkmI/8wIR3/IxkV/xgSDv8UEAv/GhMP/xsUEf8ZEw//GRIO/xgRDv8XEQ3/JBoV/yUbFf8mHBb/JxwW/ygdF/8oHhf/KR4Y/yofGP8rHxn/LCAZ/y0hGv8uIRr/LyIb/zAjG/8wIxz/MSUe/zIrKP8xLi3/MDQ4/zZSZv8+eaH/Q5XN/0Oj5P9Apuz/O6Pr/zeZ3v80hsH/MGqU/yxJXv8qMDX/KCgp/yQhIP8hGhb/HxcS/x0VEf8cFRD/GxQP/xoUD/8bFQ//HBUR/x4WEv8eFhL/GxQQ/xoTEP8ZEw//GRIP/xgSDv8XEQ3/JBoV/yUbFf8mHBb/JxwW/ygdF/8pHhf/KR4Y/yofGP8rIRn/LSEa/y0hGv8uIhr/LyIb/zAjG/8xIxz/MiQc/zIlHf8yKCL/Miwp/zAsKv8vLS7/MDY7/zBATP8wRlf/L0ZW/y4+Sv8sMzn/Kyss/ykoKP8oJST/Jh8c/yUcF/8lGxX/JRsW/yQaFf8jGhX/IhkU/yEYFP8gGBP/HhYS/x0WEf8cFRH/GxQQ/xoUEP8ZEw//GRIP/xgSDv8XEQ7/JBoV/yUbFf8mHBb/JxwW/ygdF/8pHhf/KR4Y/ysgGf8oHRb/JhoT/y4iG/8uIRr/LyIb/zAjG/8xIxz/MiQc/zIlHf8yJB3/MSQd/zAmIP8wKCT/Lykm/y4oJv8tKCX/LCcl/ysnJP8qJiT/KSMg/yggG/8nHRj/JhwW/yUbFv8kGxX/JBoV/yMZFP8iGRT/IRgT/yAXE/8fFxL/HhYS/x0VEf8cFRH/GxQQ/xoUEP8ZEw//GRIP/xgSDv8XEQ7/JBoV/iUbFf8mHBb/JxwW/ygdF/8oHhf/KR8Y/yccFf83LCf/Rjs1/yoeFv8vIhv/LyIb/zAjG/8xIxz/MSQc/zIkHP8xJBz/MSQc/zAjG/8vIhv/LiIb/y0iG/8sIhz/LCEb/ysgGv8pHxn/KR4Y/ygdF/8nHRf/JhwW/yUbFv8kGxX/IxoV/yMZFP8iGRT/IRgT/yAXE/8gGBP/HhYS/x0VEf8cFRH/GxQQ/xoUEP8ZEw//GRIP/xgSDv8XEQ3+IxoU9SUbFf8mGxb/JhwW/ycdF/8oHRf/Kh8Z/yMXEP9ORD//dGxo/yQXEP8vIxz/LiIb/y8iG/8wIxv/MCMc/zEjHP8xIxz/MCMc/zAjG/8vIhv/LiIa/y0hGv8sIBn/LCAZ/ysfGP8qHhj/KR4X/ygdF/8nHRf/JhwW/yUbFv8kGxX/IxoV/yIZFP8hGRT/IRgT/x8WEv8YEAv/HhYS/x0VEf8cFRH/GxQQ/xoTEP8ZEw//GBIO/xgSDv8WEA30IxoU1yUbFv8lGxX+JhwW/ycdF/8oHRf/KR4Y/ysfGf8oHBX/JRkS/y0hGv8tIRr/LiEa/y8iG/8vIhv/MCMb/zAjG/8wIxv/LyIb/y8iG/8uIhr/LiEa/y0hGv8sIBn/Kx8Z/yofGP8pHhj/KR4X/ygdF/8nHBb/JhwW/yUbFf8kGhX/IxoU/yIZFP8hGRT/IBcS/yQbFv9FPjr/HhYR/x0VEf8cFRH/GxQQ/xoTD/8ZEw//GBIO/hgSDv8WEA3XIxkUmCYcFv8lGxX8JhwW/yccFv8oHRf/KR4X/ykeGP8rIBn/LCEa/ywgGf8tIBn/LSEa/y4hGv8uIhv/LyIb/y8iG/8vIhv/LyIb/y4iGv8uIRr/LSEa/ywgGf8sIBn/Kx8Y/yofGP8pHhj/KB0X/ycdF/8mHBb/JhsW/yUbFf8kGhX/IxoU/yIZFP8hGBP/HxcS/yIaFf88NTH/HhYR/x0VEf8cFRD/GxQQ/xoTD/8ZEw//GBIO/BkSDv8XEA2YJBsSOCQbFf4lGxX9JhwW/yccFv8nHRf/KB0X/ykeGP8qHhj/Kx8Y/ysfGf8sIBn/LSEa/y0hGv8uIRr/LiEa/y4hGv8uIRr/LiEa/y0hGv8tIRr/LCAZ/ywgGf8rHxn/Kh8Y/yoeGP8pHhf/KB0X/ycdF/8mHBb/Jx0Y/yYcFv8jGhX/IxoU/yIZFP8hGBP/IBgT/x4WEf8YEAz/HRYR/x0VEf8cFBD/GxQQ/xoTD/8ZEw//GBIO/RcSDv4WEg04AAAAACMZFbQnHBf/JRsV+yYcFv8nHBb/KB0X/ygeF/8pHhj/Kh8Y/ysfGP8rHxn/LCAZ/ywgGf8tIRn/LSEa/y0hGv8tIRr/LSEa/y0hGv8sIBn/LCAZ/ysfGf8qHxj/Kh4Y/ykeGP8oHRf/Jx0X/yccF/8jGRP/MSgi/y0kH/8hGBL/IxkU/yIZFP8hGBP/IBcT/x8XEv8fFxP/HRYR/xwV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'
function Set-Get($k, $def) { $f = Join-Path $dl 'efp_link_settings.json'; try { if (Test-Path $f) { $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; if ($null -ne $j.$k) { return $j.$k } } } catch {}; return $def }
function Set-Put($k, $v) { $f = Join-Path $dl 'efp_link_settings.json'; $o = @{}; try { if (Test-Path $f) { $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } } } catch {}; $o[$k] = $v; try { ConvertTo-Json -InputObject $o | Set-Content -LiteralPath $f -Encoding UTF8 } catch {} }
function Mark-Pref { $f = Join-Path $dl 'efp_link_settings.json'; try { if (Test-Path $f) { $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; if ($null -ne $j.markInSpace) { return [bool]$j.markInSpace } } } catch {}; return $true }
function Mark-SetPref($on) { $f = Join-Path $dl 'efp_link_settings.json'; $o = @{}; try { if (Test-Path $f) { $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } } } catch {}; $o.markInSpace = [bool]$on; try { ConvertTo-Json -InputObject $o | Set-Content -LiteralPath $f -Encoding UTF8 } catch {}; if (-not $on) { $script:mkOn = $null } }
function Mark-Start($o) { if (-not $o -or -not $o.ball_id) { return }; try { if (-not $script:panel.Tag.eMark.Checked) { return } } catch {}; $script:mkOn = @{ ball = [string]$o.ball_id; name = [string]$o.name; until = (Get-Date).AddSeconds(14); n = 0 }; $script:mkNext = Get-Date }
function Mark-Tick {
    $m = $script:mkOn; if (-not $m) { return }; $now = Get-Date; if ($now -lt $script:mkNext) { return }
    if ($now -gt $m.until) { $script:mkOn = $null; return }
    $script:mkNext = $now.AddMilliseconds(1000); $m.n++
    if ($m.n % 2 -eq 0) { return }   # on for a second, off for a second: a slow blink
    $pos = Ship-Pos; $g = Read-One 'get_direction' @{ ball_id = $m.ball }; if (-not $pos -or -not $g.ok) { return }
    $gd = @($g.data)[0]; $dv = @($gd.direction | ForEach-Object { [double]$_ }); if ($dv.Count -ne 3) { return }
    $cd = [double]$(if ($null -ne $gd.centre_distance) { $gd.centre_distance } else { $gd.distance })
    $tp = @(($pos[0] + $dv[0] * $cd), ($pos[1] + $dv[1] * $cd), ($pos[2] + $dv[2] * $cd))
    $col = '#ffcc33'; $sz = [math]::Max(300.0, $cd * 0.03)
    $r = Mk-Do 'draw_line' @{ x1 = $pos[0]; y1 = $pos[1]; z1 = $pos[2]; x2 = $tp[0]; y2 = $tp[1]; z2 = $tp[2]; color = $col; key = 'efp-mark'; seconds = 0.95; width = 3 }
    if (-not $r.ok) { return }
    $k = 0; foreach ($ax in @(@(1, 0, 0), @(0, 1, 0), @(0, 0, 1))) { $k++
        [void](Mk-Do 'draw_line' @{ x1 = $tp[0] - $ax[0] * $sz; y1 = $tp[1] - $ax[1] * $sz; z1 = $tp[2] - $ax[2] * $sz; x2 = $tp[0] + $ax[0] * $sz; y2 = $tp[1] + $ax[1] * $sz; z2 = $tp[2] + $ax[2] * $sz; color = $col; key = "efp-mark$k"; seconds = 0.95; width = 4 }) }
}

# ---- PvP combat, through 'EFP Planner Combat' (observe, combat), paired the first time you use it.
# Only the ship you pick and only after you confirm; never a friendly (IFF) ship; stops by itself when the ship is gone.
$CombatProgram = 'EFP Planner Combat'; $CombatScopes = 'observe,combat'
$CombatCmds = @('lock_target', 'unlock_target', 'cancel_lock', 'select_target', 'fire_weapon', 'aim_weapon', 'stop_weapon')   # the only things it may ever send
$script:kbc = New-Conn $CombatProgram; $script:cbPairAt = [datetime]::MinValue; $script:cbShips = @(); $script:cbWpns = @(); $script:cb = $null; $script:cbAt = [datetime]::MinValue
function Cb-Do($name, $params) {
    if ($CombatCmds -notcontains $name) { throw "refusing $name" }
    $r = $null; $script:cbNeedPair = $false
    try { if (-not $script:kbc.proc -or $script:kbc.proc.HasExited) { Conn-Start $script:kbc }; $r = Conn-Tool $script:kbc 'call_command' @{ name = $name; params = $params } } catch { $r = [ordered]@{ ok = $false; error = @{ message = "$_" }; data = @() } }
    if (-not $r.ok) { $e = Ind-Err $r
        if ($e -match 'not_paired|scope_denied|not paired|NotPaired|unknown program|no answer') {
            if (((Get-Date) - $script:cbPairAt).TotalMinutes -ge 3) { $script:cbPairAt = Get-Date; Conn-Stop $script:kbc
                try { Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$CombatProgram`"", '--scopes', $CombatScopes) -WindowStyle Hidden | Out-Null } catch {} }
            $script:cbNeedPair = $true; Say "In the game, a window asks to allow '$CombatProgram' (observe, combat): click Allow, then press the button again." 'Yellow' } }
    return $r
}
function Cb-Note($t, $c = 'DarkGray') { try { $script:panel.Tag.pCb.Text = $t } catch {}; try { $script:panel.Tag.eWhere.Text = $t } catch {}; Say "PvP: $t" $c }
# Shoot from the PvE tab: the same lock, aim and fire as the PvP tab (asks first), aimed at the NPC ship you picked, with every ready weapon
function Pve-Shoot($o) {
    $P = $script:panel.Tag; Cb-Load -Npc
    $i = -1; for ($k = 0; $k -lt @($script:cbShips).Count; $k++) { if ([string]@($script:cbShips)[$k].ball_id -eq [string]$o.ball_id) { $i = $k; break } }
    if ($i -lt 0) { Cb-Note "$($o.name) isn't in reach of your sensors any more: Approach it first" 'Yellow'; return }
    $P.pTgt.SelectedIndex = $i; if ($P.pWpn.Items.Count) { $P.pWpn.SelectedIndex = 0 }
    Cb-Act 'fire'
}
# the PvP tab lists players' ships only; PvE Shoot loads NPC ships too (-Npc)
function Cb-Load([switch]$Npc) {
    try {
        $P = $script:panel.Tag
        $r = Read-One 'list_ships' @{ distance = 1e9 }; $script:cbShips = @(); if ($r.ok) { $script:cbShips = @(@(@($r.data)[0].ships) | Where-Object { $_ -and $_.resolved -ne $false -and [string]$_.pilot_name -ne [string]$script:char -and ($Npc -or -not $_.npc) } | Select-Object -First 30) }
        $showEmpty = $true; try { $showEmpty = $P.gEmpty.Checked } catch {}
        $showFr = $true; try { $showFr = $P.gFriend.Checked } catch {}
        if (-not $showFr -and -not $Npc) { $script:cbShips = @($script:cbShips | Where-Object { $_.attacking_me -or $_.targeting_me -or (Stand-Of $_).s -ne 'friendly' }) }
        if (-not $showEmpty -and -not $Npc) { $script:cbShips = @($script:cbShips | Where-Object { $_.npc -or $_.pilot_id -or $_.pilot_name -or $_.attacking_me -or $_.targeting_me -or ($script:myBalls -and $script:myBalls.ContainsKey([string]$_.ball_id)) }) }
        # how fast each ship's distance to you changes (m/s; minus = closing in), from the last read
        $now = Get-Date; if ($null -eq $script:cbPrev) { $script:cbPrev = @{}; $script:cbRate = @{} }
        foreach ($x in $script:cbShips) { $bk = [string]$x.ball_id; $dd = [double]$x.distance; $pv = $script:cbPrev[$bk]
            if ($pv) { $dt = ($now - $pv.t).TotalSeconds; if ($dt -ge 1 -and $dt -le 60) { $script:cbRate[$bk] = ($dd - $pv.d) / $dt } elseif ($dt -gt 60) { [void]$script:cbRate.Remove($bk) } }
            if (-not $pv -or ($now - $pv.t).TotalSeconds -ge 1) { $script:cbPrev[$bk] = @{ d = $dd; t = $now } } }
        $P.pTgt.Items.Clear(); foreach ($x in $script:cbShips) { [void]$P.pTgt.Items.Add("$(if ($x.npc) { 'NPC ' } elseif ($x.iff -eq 'friendly') { 'FRIENDLY ' })$(if ($x.pilot_name) { $x.pilot_name } else { $x.name }) - $($x.type_name) - $(Panel-Dist $x.distance)$(if ($x.attacking_me) { ' (attacking you)' } elseif ($x.targeting_me) { ' (locked you)' })") }
        if ($script:cbShips.Count) { $P.pTgt.SelectedIndex = 0 }
        Pvp-Fill
        $a = Read-One 'list_abilities' @{}; $script:cbWpns = @()
        if ($a.ok) { foreach ($m in @(@($a.data)[0].modules)) { if ($m -and $m.online -and @($m.abilities | Where-Object { @($_.commands) -contains 'fire_weapon' -and $_.usable }).Count) { $script:cbWpns += [pscustomobject]@{ id = [string]$m.module_id; name = [string]$m.name; beam = ([string]$m.fire_mode -eq 'beam') } } } }
        $P.pWpn.Items.Clear(); if ($script:cbWpns.Count -gt 1) { [void]$P.pWpn.Items.Add("All weapons ($($script:cbWpns.Count))") }; foreach ($w in $script:cbWpns) { [void]$P.pWpn.Items.Add("$($w.name)$(if ($w.beam) { ' (beam)' })") }
        if ($P.pWpn.Items.Count) { $P.pWpn.SelectedIndex = 0 }
        Cb-Note "$($script:cbShips.Count) ship(s), $($script:cbWpns.Count) weapon(s) ready to fire"
    } catch { Say "PvP list: $_" 'Yellow' }
}
function Cb-Pick {
    $P = $script:panel.Tag; $i = $P.pTgt.SelectedIndex; if ($i -lt 0 -or $i -ge $script:cbShips.Count) { return $null }; return $script:cbShips[$i]
}
function Cb-Guns {
    $P = $script:panel.Tag; $i = $P.pWpn.SelectedIndex; if ($i -lt 0) { return @() }
    if ($script:cbWpns.Count -gt 1) { if ($i -eq 0) { return @($script:cbWpns) }; return @($script:cbWpns[$i - 1]) }
    return @($script:cbWpns[$i])
}
function Cb-Act($w) {
    if ($w -eq 'cease') { Cb-Cease 'you pressed Cease'; return }
    $t = Cb-Pick
    if ($w -eq 'unlock') { if ($script:cb) { Cb-Cease 'unlocking' }; if ($t) { $r = Cb-Do 'unlock_target' @{ ball_id = [string]$t.ball_id }; Cb-Note $(if ($r.ok) { "Unlocked $(if ($t.pilot_name) { $t.pilot_name } else { $t.name })" } else { "Unlock: $(Ind-Err $r)" }) }; return }
    if (-not $t) { Cb-Note 'Press Ships and pick a ship first' 'Yellow'; return }
    $nm = if ($t.pilot_name) { "$($t.pilot_name) ($($t.type_name))" } else { [string]$t.name }
    if ($t.iff -eq 'friendly') { Cb-Note "$nm shows as friendly (IFF): EFP Link won't lock or fire at it" 'Yellow'; return }
    if ($w -in @('lock', 'fire')) { $sd = Stand-Of $t; if ($sd.s -eq 'friendly') { Cb-Note "$nm is friendly ($($sd.why)): EFP Link won't lock or fire at it" 'Yellow'; return } }
    if ($w -eq 'lock') { $r = Cb-Do 'lock_target' @{ ball_id = [string]$t.ball_id }; if (-not $script:cbNeedPair) { Cb-Note $(if ($r.ok) { "Locked $nm$(if (@($r.data)[0].locked -eq $false) { ' (still locking)' })" } else { "Lock refused: $(Ind-Err $r)" }) $(if ($r.ok) { 'Green' } else { 'Yellow' }) }; return }
    if ($w -eq 'fire') {
        $g = @(Cb-Guns); if (-not $g.Count) { Cb-Note 'No weapon ready to fire: press Ships to list them' 'Yellow'; return }
        $ok = [System.Windows.Forms.MessageBox]::Show("Fire on $nm at $(Panel-Dist $t.distance)?`n`nThis attacks that ship with: $(($g | ForEach-Object { $_.name }) -join ', '). EFP Link keeps aiming at it until you press Cease, it is gone, or shots keep failing.", 'EFP Link: open fire?', 'YesNo', 'Warning')
        if ($ok -ne 'Yes') { Cb-Note 'Not fired'; return }
        $l = Cb-Do 'lock_target' @{ ball_id = [string]$t.ball_id }; if ($script:cbNeedPair) { return }
        $script:cb = @{ ball = [string]$t.ball_id; name = $nm; guns = $g; on = @{}; fails = 0; at = Get-Date }
        Cb-Note "Firing at $nm" 'Red'; $script:cbAt = [datetime]::MinValue
    }
}
function Cb-Cease($why) {
    $c = $script:cb; $script:cb = $null; if (-not $c) { return }
    foreach ($w in $c.guns) { if ($w.beam -and $c.on[$w.id]) { try { Cb-Do 'stop_weapon' @{ module_id = $w.id } | Out-Null } catch {} } }
    Cb-Note "Ceased fire on $($c.name): $why" 'Yellow'
}
function Cb-Tick {
    $c = $script:cb; if (-not $c) { return }
    if (((Get-Date) - $script:cbAt).TotalMilliseconds -lt 700) { return }; $script:cbAt = Get-Date
    $d = Read-One 'get_direction' @{ ball_id = $c.ball }
    if (-not $d.ok) { Cb-Cease "$($c.name) is gone ($(Ind-Err $d))"; return }
    $dd = @($d.data)[0]; $v = @($dd.direction | ForEach-Object { [double]$_ }); if ($v.Count -ne 3) { $c.fails++; if ($c.fails -ge 5) { Cb-Cease 'no direction to it' }; return }
    $p = @{ x = $v[0]; y = $v[1]; z = $v[2] }
    $hit = 0
    foreach ($w in $c.guns) {
        $r = if ($w.beam -and $c.on[$w.id]) { Cb-Do 'aim_weapon' (@{ module_id = $w.id } + $p) } else { Cb-Do 'fire_weapon' (@{ module_id = $w.id } + $p) }
        if ($r.ok) { $hit++; if ($w.beam) { $c.on[$w.id] = $true } }
        else { $e = Ind-Err $r; if ($e -match 'not_firing') { $c.on[$w.id] = $false } elseif ($e -notmatch 'cooldown') { Say "PvP: $($w.name): $e" 'DarkGray' } }
    }
    if ($hit) { $c.fails = 0; try { $script:panel.Tag.pCb.Text = "Firing at $($c.name), $(Panel-Dist $dd.distance) away" } catch {} } else { $c.fails++; if ($c.fails -ge 8) { Cb-Cease 'the weapons kept failing' } }
}
# ---- Ship tab: modules and fuel, through 'EFP Planner Ship' (observe, ship, cargo), paired the first time you use it
$ShipProgram = 'EFP Planner Ship'; $ShipScopes = 'observe,ship,cargo'
$ShipCmds = @('set_module_online', 'activate_module', 'deactivate_module', 'refuel')   # the only things it may ever send
$script:hc = New-Conn $ShipProgram; $script:shipAt = $null; $script:shipPairAt = [datetime]::MinValue; $script:fuelAt = [datetime]::MinValue; $script:fuelPct = $null
function Ship-Do($name, $params, $what, [switch]$NoLoad) {
    if ($ShipCmds -notcontains $name) { return $false }
    $r = $null
    try { if (-not $script:hc.proc -or $script:hc.proc.HasExited) { Conn-Start $script:hc }; $r = Conn-Tool $script:hc 'call_command' @{ name = $name; params = $params } } catch { $r = [ordered]@{ ok = $false; error = @{ message = "$_" }; data = @() } }
    if ($r.ok) { Say "Ship: $what done" 'Green'; $d = @($r.data)[0]; if ($d -and $d.note) { Say "  $($d.note)" 'DarkGray' } }
    else { $e = Ind-Err $r; $script:shipErr = [string]$e
        if ($e -match 'not_paired|scope_denied|not paired|NotPaired|unknown program|no answer') {
            if (((Get-Date) - $script:shipPairAt).TotalMinutes -ge 3) { $script:shipPairAt = Get-Date; Conn-Stop $script:hc
                try { Start-Process -FilePath $script:exe -ArgumentList @('pair', '--character', "`"$($script:char)`"", '--program', "`"$ShipProgram`"", '--scopes', $ShipScopes) -WindowStyle Hidden | Out-Null } catch {} }
            Say "In the game, a window asks to allow '$ShipProgram' (observe, ship, cargo): click Allow, then press the button again." 'Yellow' }
        else { Say "Ship: $what refused: $e" 'Yellow' } }
    if (-not $NoLoad) { Ship-Load }; return [bool]$r.ok
}
# the same action on every module picked, one after the other (skips ones already in that state; stops if the game asks to pair first)
function Ship-Many($its, $name, $extra, $verb, $stateWord, $want) {
    $its = @($its | Where-Object { $_ }); if (-not $its.Count) { return }
    $keep = @($its | ForEach-Object { [string]$_.Tag }); $done = 0; $skip = 0; $fail = 0
    $tgt = 0
    foreach ($it in $its) {
        if ($name -ne 'set_module_online' -and $it.Name) { $tgt++; if ($its.Count -eq 1) { Say $(if ($it.Name -eq 'mine') { "Ship: $($it.Text) only runs on a target: on a rock from the Mining tab, or on a ship or NPC from the PvP / PvE tab (it fires only after you confirm)" } else { "Ship: $($it.Text) is a weapon: it fires on a target from the PvP / PvE tab (only after you confirm), or from the game" }) 'Yellow' }; continue }
        if ($stateWord) { $isOn = ([string]$it.SubItems[1].Text) -like "$stateWord*"; if ($isOn -eq $want) { $skip++; continue } }
        $prm = @{ module_id = [string]$it.Tag }; foreach ($k in $extra.Keys) { $prm[$k] = $extra[$k] }
        $script:shipErr = ''
        if (Ship-Do $name $prm "$verb $($it.Text)" -NoLoad) { $done++ } else { $fail++; if ($script:shipErr -match 'not_paired|scope_denied|not paired|NotPaired|unknown program|no answer') { break } }
        if ($its.Count -gt 1) { Start-Sleep -Milliseconds 150 }
    }
    if ($its.Count -eq 1 -and $skip) { Say "Ship: $($its[0].Text) is already $(if ($want) { $stateWord } else { 'not ' + $stateWord })" 'DarkGray' }
    if ($its.Count -gt 1) { Say "Ship: $verb on $($its.Count) picked: $done done$(if ($skip) { ", $skip skipped (already $(if ($want) { $stateWord } else { 'not ' + $stateWord }))" })$(if ($tgt) { ", $tgt skipped (lasers and guns need a target: Mining tab for rock, PvP / PvE tab for ships and NPCs)" })$(if ($fail) { ", $fail refused" })" $(if ($fail) { 'Yellow' } else { 'Green' }) }
    Ship-Load
    try { foreach ($i in $script:panel.Tag.hList.Items) { if ($keep -contains [string]$i.Tag) { $i.Selected = $true } } } catch {}   # the same modules stay picked for the next press
}
function Ship-Load {
    try {
        $P = $script:panel.Tag; $script:shipAt = Get-Date
        $r = Read-One 'list_modules' @{}; if (-not $r.ok) { $P.hFuelL.Text = "The game didn't list your modules: $(Ind-Err $r)"; return }
        $ms = @(@($r.data)[0].modules | Where-Object { $_ })
        $f = 0.0; $c = 0.0; foreach ($m in $ms) { if ($m.reserve_fuel) { $f += [double]$m.reserve_fuel.fuel; $c += [double]$m.reserve_fuel.capacity } }
        $script:fuelPct = if ($c -gt 0) { 100 * $f / $c } else { $null }
        $P.hFuelL.Text = $(if ($c -gt 0) { 'Fuel: {0:N0} of {1:N0} kg ({2:N0}%)' -f $f, $c, $script:fuelPct } else { 'Fuel: no fuel bays read' }); $P.hFuel.Value = [int][math]::Max(0, [math]::Min(100, [double]$script:fuelPct))
        $v = $P.hList; $v.BeginUpdate(); $v.Items.Clear()
        foreach ($m in ($ms | Sort-Object { -[int][bool]$_.can_activate }, group_name, type_name)) {
            if ($P.hOnly.Checked -and -not $m.can_activate) { continue }
            if (-not $P.hOnly.Checked -and -not $m.power_switch -and -not $m.can_activate) { continue }
            $st = if ($m.active) { 'active' } elseif ($m.online -and $m.ready) { 'ready' } elseif ($m.online) { 'online' } elseif ($m.offline_reason) { 'offline: ' + $m.offline_reason } else { 'offline' }
            if ($m.charge) { $st += " ($($m.charge.type_name)$(if ($null -ne $m.charge.health) { ' ' + [int](100 * [double]$m.charge.health) + '%' }))" }
            $it = New-Object System.Windows.Forms.ListViewItem([string]$m.type_name); [void]$it.SubItems.Add($st); [void]$it.SubItems.Add([string]$m.group_name); $it.Tag = [string]$m.module_id
            $cm = @($m.abilities | ForEach-Object { @($_.commands) }); $it.Name = $(if ($cm -contains 'start_mining' -or $m.group_name -match 'Extractor|Cutting|Mining') { 'mine' } elseif ($cm -contains 'fire_weapon') { 'weapon' } else { '' })
            if ($it.Name) { $it.SubItems[1].Text += $(if ($it.Name -eq 'mine') { ' · Mining / PvP tab' } else { ' · PvP tab' }) }
            if ($m.active) { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#7ee8a8') } elseif (-not $m.online) { $it.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#ff9b94') }
            [void]$v.Items.Add($it)
        }
        $v.EndUpdate()
    } catch { try { $script:panel.Tag.hList.EndUpdate() } catch {}; Say "Ship tab: $_" 'Yellow' }
}
function Ship-Fuel($why) {
    # only the fuel picked on the Ship tab (C-Fuel 98666 or D-Fuel 98667): a tank holds one fuel, and the game won't mix them
    $ft = 'D'; try { if ($script:panel.Tag.hFType.SelectedIndex -eq 0) { $ft = 'C' } } catch {}
    $tid = $(if ($ft -eq 'C') { '98666' } else { '98667' })
    $have = 0.0; try { $have = (@(@($script:reads['list_cargo'].data[0].items) | Where-Object { $_ -and [string]$_.type_id -eq $tid } | ForEach-Object { [double]$_.quantity }) | Measure-Object -Sum).Sum } catch {}
    if (-not ($have -gt 0)) { Say "Ship: no $ft-Fuel in your cargo to load (pick the other fuel on the Ship tab if that's what you carry)" 'Yellow'; return }
    $script:shipErr = ''
    if (Ship-Do 'refuel' @{ type_id = $tid; amount = 0 } "$why ($ft-Fuel)") { return }
    if ($script:shipErr -match 'other_fuel') { $other = $(if ($ft -eq 'C') { 'D' } else { 'C' })
        Say "Your tank still holds $other-Fuel, and the game won't mix fuels in a tank. Pick 'Load $other-Fuel' on the Ship tab, or burn the tank down first" 'Yellow'
        try { if ($script:panel.Tag.hAuto.Checked) { $script:fuelAt = (Get-Date).AddMinutes(10) } } catch {} }   # Top up: don't retry every minute
    elseif ($script:shipErr -match 'tank_full') { Say 'Ship: the tank is already full' 'DarkGray' }
}
# with "Top up" ticked: every minute, load fuel when the tank is below the level set
function Ship-AutoFuel {
    if (-not $script:panel -or $script:panel.IsDisposed) { return }
    $P = $script:panel.Tag; if (-not $P.hAuto.Checked) { return }
    if (((Get-Date) - $script:fuelAt).TotalSeconds -lt 60) { return }
    $script:fuelAt = Get-Date; Ship-Load
    if ($null -ne $script:fuelPct -and $script:fuelPct -lt [double]$P.hPct.Value) { Ship-Fuel ('Top up from {0:N0}%' -f $script:fuelPct) }
}
function Panel-Log($line) {
    [void]$script:plog.Insert(0, $line); while ($script:plog.Count -gt 150) { $script:plog.RemoveAt($script:plog.Count - 1) }
    if ($script:panel -and -not $script:panel.IsDisposed) { try { $script:panel.Tag.log.Text = (@($script:plog) -join "`r`n") } catch {} }
}
function Panel-Pump {
    if (-not $script:panel -or $script:panel.IsDisposed) { return }
    try {
        [System.Windows.Forms.Application]::DoEvents()
        $k = [EfpPanelForm]::Last
        if ($k -ne 0) {
            [EfpPanelForm]::Last = 0; $f = $script:panel
            if ($k -eq 1) { if ($f.Visible) { $f.Hide(); Say 'Panel hidden: Ctrl+Shift+O or the EFP Link icon by the clock brings it back' 'DarkGray' } else { Panel-Bring $f } }
            elseif ($k -eq 2) { $script:through = -not $script:through; if ($f.Opacity -ge 1) { $f.Opacity = 0.99 }; $f.Through($script:through); Say $(if ($script:through) { 'Clicks pass through the panel to the game (Ctrl+Shift+L, or the EFP Link icon by the clock, to use it again)' } else { 'The panel takes clicks again' }) 'DarkGray' }
            elseif ($k -eq 11) { $script:through = $false; Panel-Bring $f }
            elseif ($k -eq 12) { $script:through = $false; $f.Through($false); Say 'The panel takes clicks again' 'DarkGray' }
            elseif ($k -eq 3) { $op = @(1.0, 0.85, 0.7, 0.55); $script:alphaI = ($script:alphaI + 1) % $op.Count; $f.Opacity = $op[$script:alphaI]; if ($script:through) { $f.Through($true) } }
        }
    } catch {}
}
# bring the panel back: shown, not minimised, on a screen you can see, drawn solid and taking clicks, in front
function Panel-Bring($f) {
    try { $f.Show(); if ($f.WindowState -eq 'Minimized') { $f.WindowState = 'Normal' }
        $on = $false; foreach ($sc in [System.Windows.Forms.Screen]::AllScreens) { if ($sc.WorkingArea.IntersectsWith($f.Bounds)) { $on = $true; break } }
        if (-not $on) { $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea; $f.Location = New-Object System.Drawing.Point(($wa.Right - $f.Width), ($wa.Top + 80)) }
        $f.Through($script:through); $f.TopMost = $false; $f.TopMost = $true; $f.BringToFront(); $f.Activate() } catch {}
}
function Panel-Update([switch]$Force) {
    Panel-Pump
    if (-not $script:panel -or $script:panel.IsDisposed) { return }
    if (-not $Force -and $script:seq -eq $script:pseq) { return }
    $script:pseq = $script:seq
    $P = $script:panel.Tag; $nl = "`r`n"
    $ship = ''; try { $ship = [string]$script:reads['get_ship_state'].data[0].ship_name } catch {}
    try { $P.who.Text = "$($script:char)"; $P.where.Text = (@($ship, $script:sysKey) | Where-Object { $_ }) -join ' - ' } catch {}
    $st = [string]$script:pl.state; $mode = $script:pl.mode
    # Status
    try {
        $names = @{ travel = 'Travelling'; 'tr-cast' = 'Casting to the gate'; 'tr-close' = 'Flying to the gate'; 'tr-jump' = 'Jumping'; 'dl-xfer' = 'At the dock'; 'go-step' = 'On the way'; 'mn-mine' = 'Mining'; next = 'Picking the next stop'; moving = 'Moving'; reading = 'Reading'; pairing = 'Waiting for pairing' }
        $nice = if ($names[$st]) { $names[$st] } elseif ($st) { (Get-Culture).TextInfo.ToTitleCase($st) } else { 'Idle' }
        $wait = $false; $pct = -1
        if ($mode -eq 'mine' -and $script:mn) { $m = $script:mn; $P.job.Text = 'Auto-miner' + $(if ($m.loops) { " - trip $([int]$m.loop + 1) of $($m.loops)" } else { '' }); $pct = [int][math]::Round(100 * [double]$m.fill) }
        elseif ($mode -eq 'deliver' -and $script:dv) { $d = $script:dv; $wait = [bool]$d.wait; $P.job.Text = "Courier - run $([int]$d.i + 1) of $(@($d.runs).Count)"; if ([string]$d.progress -match '([\d.]+)\s*of\s*([\d.]+)') { $pct = [int][math]::Round(100 * [double]$Matches[1] / [math]::Max(1, [double]$Matches[2])) } }
        elseif ($st -in $Busy) { $P.job.Text = $(if ($mode -eq 'travel') { 'Travel' } else { 'Exploring' }) }
        else { $P.job.Text = 'Nothing running'; $nice = 'Start mining from the map, deliveries from the planner' }
        $P.state.Text = $nice; $P.msg.Text = [string]$script:pl.msg; $P.msg.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($(if ($wait) { '#ffb86b' } else { '#c7d2dc' }))
        $P.bar.Visible = $pct -ge 0; if ($pct -ge 0) { $P.bar.Value = [math]::Max(0, [math]::Min(100, $pct)) }
        $P.cont.Enabled = $wait; $P.stop.Enabled = $st -in $Busy
    } catch {}
    # Mining
    try {
        $L = @()
        if ($script:mn) { $m = $script:mn; $L += "Run: trip $([int]$m.loop + 1) of $($m.loops)" + $(if ($m.hub) { " - unloading at $($m.hub.name)" } else { '' }); if ($m.rockName) { $L += "Rock: $($m.rockName)" }; $L += "Hold: $([int][math]::Round(100 * [double]$m.fill))% full"; if ($m.total) { $L += "Mined so far: $([math]::Round([double]$m.total).ToString('N0'))" }; if ($m.leg) { $L += "Now: $($m.leg)" } }
        else { $L += 'No mining run in this session yet.' }
        try { $bs = @($script:reads['get_beam_state'].data); if ($bs.Count -and $bs[0]) { $act = @($bs | ForEach-Object { $_.beams } | Where-Object { $_ -and $_.active }).Count; $L += "Beams active: $act" } } catch {}
        if ($script:lastMine) { $L += ''; $L += 'Last run: ' + $(if ($script:lastMine.site.name) { $script:lastMine.site.name } else { 'site picked on the map' }) + $(if ($script:lastMine.loops) { " - $($script:lastMine.loops) trip(s)" } else { '' }) }
        if ((Get-Date) -ge $script:mInfoHold -or $st -in $Busy) { $P.mInfo.Text = $L -join $nl }; $P.mAgain.Enabled = [bool]$script:lastMine -and -not ($st -in $Busy); $P.mStop.Enabled = $st -in $Busy
    } catch {}
    # Scan
    try {
        $L = @(); $sg = @(); try { $sg = @($script:reads['list_signatures'].data[0].signatures) | Where-Object { $_ } } catch {}
        $SIG = @{ GR = 'gravity'; EM = 'EM'; MASS = 'mass'; BASE = 'base'; TEMP = 'heat' }
        $L += "Unresolved signatures: $($sg.Count)"
        foreach ($s in $sg) { $top = ''; try { $top = ($s.bars.PSObject.Properties | Sort-Object { -[double]$_.Value } | Select-Object -First 1).Name } catch {}; $kind = if ($SIG[$top]) { $SIG[$top] } else { $top }
            $L += " - $($s.title)  $kind$(if ($s.count -gt 1) { ", may be $($s.count) objects" })  at $(Panel-Dist $s.distance)" }
        $sites = @(); try { $sites = @($script:reads['list_sites'].data[0].sites) | Where-Object { $_ } } catch {}
        if ($sites.Count) { $L += ''; $L += "Sites: $($sites.Count)"; $nb = @{}; try { foreach ($o in @($script:reads['list_nearby'].data[0].objects)) { if ($o) { $nb[[string]$o.ball_id] = $(if ($o.name) { $o.name } else { $o.type_name }) } } } catch {}
        if ($sites.Count) { foreach ($x in ($sites | Select-Object -First 12)) { $L += " - $(if ($nb[[string]$x.site_id]) { $nb[[string]$x.site_id] } elseif ($x.name) { $x.name } else { $x.kind })$(if ($x.distance) { '  at ' + (Panel-Dist $x.distance) })" } } }
        $L += ''; $L += 'A signature becomes a real object once its signal is strong enough: wait, fly within 20 km, or scan in the game.'
        $P.sInfo.Text = $L -join $nl
    } catch {}
    # System: what the pilot is doing, above the list
    try { if ($st -in $Busy -and $mode -eq 'travel') { $P.yInfo.Text = "Travelling: $([string]$script:pl.msg)" } elseif ($script:sysAt -and $script:sysNote) { $P.yInfo.Text = $script:sysNote }; $P.yStop.Enabled = $st -in $Busy; $P.aStop.Enabled = $st -in $Busy
        if ($script:sysAt -and $script:sysAtSys -ne $script:sysKey) { $script:sysAtSys = $script:sysKey; if ($P.tabs.SelectedTab.Text -eq 'System') { Sys-Load } else { $script:sysAt = $null } } } catch {}
    # PvP watch
    try {
        $L = @(); $obj = @(); try { $obj = @($script:reads['list_nearby'].data[0].objects) | Where-Object { $_ -and $_.category_name -eq 'Ship' -and [string]$_.owner_name -ne [string]$script:char } } catch {}
        $obj = @($obj | Sort-Object { [double]$_.distance })
        $L += $(if ($obj.Count) { "Other ships nearby: $($obj.Count)" } else { 'No other ships nearby.' })
        foreach ($o in ($obj | Select-Object -First 15)) { $L += " - $($o.name) ($($o.owner_name))  $(Panel-Dist $o.distance)" }
        try { $v = $script:reads['get_vitals'].data[0]; if ($v) { $L += ''; $L += 'Your ship: ' + ((@($v.PSObject.Properties | Where-Object { $_.Value -is [double] -or $_.Value -is [int] -or $_.Value -is [long] -or $_.Value -is [decimal] } | Select-Object -First 6 | ForEach-Object { "$($_.Name) $([math]::Round([double]$_.Value, 2))" })) -join ', ') } } catch {}
        if ($P.pAlert.Checked) { Pvp-Alert $obj }
    } catch {}
}
Panel-Start
Say "Reading $($script:char). Ready. Open evefrontierplanner.com: the planner and the map show  * Live  while this window is open." 'Cyan'
Say $(if ($script:panel) { 'Your browser may ask to let the site talk to this computer: allow it. Close the panel to stop EFP Link.' } else { 'Your browser may ask to let the site talk to this computer: allow it. Close this window to stop.' }) 'DarkGray'

$due = $null; $lastFull = Get-Date; $lastLight = Get-Date
while ($true) {
    if ($script:quit) { break }
    try { Upd-Tick } catch {}
    try { Stars-Tick } catch {}
    try { if ($script:indPaired -or ($script:panel.Tag.tabs.SelectedTab.Text -eq 'Industry')) { Types-Tick } } catch {}
    if ($script:wantUpd) { $script:wantUpd = $false; try { Upd-Now } catch { Say "Update: $_" 'Yellow' }; if ($script:quit) { break } }
    Panel-Update
    try { Pvp-Fast } catch {}
    try { Pair-Tick } catch { Say "Pairing: $_" 'Yellow'; $script:pairCur = $null }
    if ($script:wantCb) { $w = $script:wantCb; $script:wantCb = $null; try { Cb-Act $w } catch { Say "PvP: $_" 'Yellow' } }
    if ($script:wantPveShoot) { $o = $script:wantPveShoot; $script:wantPveShoot = $null; try { Pve-Shoot $o } catch { Say "Shoot: $_" 'Yellow' } }
    try { Cb-Tick } catch { Say "PvP: $_" 'Yellow'; try { Cb-Cease 'an error' } catch {} }
    try { Ship-AutoFuel } catch {}
    try { Ind-PlanTick } catch { Say "Planner jobs: $_" 'Yellow' }
    try { Ind-Tick } catch { if ("$_" -ne $script:indLastErr) { $script:indLastErr = "$_"; Say "Industry: $_" 'Yellow'; try { $script:panel.Tag.iInfo.Text = "Industry: $_" } catch {} } }
    # browser requests
    while ($listener.Pending()) { Serve ($listener.AcceptTcpClient()) }
    try {
        # S or Esc in this window stops Exploring too
        try { while ([Console]::KeyAvailable) { $k = [Console]::ReadKey($true); if ($k.Key -in @('S', 'Escape') -and $script:pl.state -in $Busy) { $script:wantStop = $true } } } catch {}
        if ($script:wantStop) { $script:wantStop = $false; if ($script:pl.state -in $Busy) { Pilot-Halt 'you pressed Stop' } }
        if ($script:wantExplore) { $b = $script:wantExplore; $script:wantExplore = $null; Pilot-Start $b }
        if ($script:wantFlee) { $script:wantFlee = $false; try { Flee-Now } catch { Say "FLEE: $_" 'Yellow' } }
        if ($script:wantAppr) { $o = $script:wantAppr; $script:wantAppr = $null; try { Pve-Approach $o } catch { Say "Approach: $_" 'Yellow' } }
        if ($script:wantWhere) { $script:wantWhere = $false; try { Pve-Where; Mark-Start (Pve-Sel) } catch {} }
        try { Mark-Tick } catch {}
        if ($script:wantRocks) { $script:wantRocks = $false; try { Rock-Load } catch { Say "Rocks: $_" 'Yellow' } }
        if ($script:wantRockWhere) { $script:wantRockWhere = $false; try { $o = Rock-Sel; if ($o) { $script:mInfoHold = (Get-Date).AddSeconds(25); Pve-Where $o $script:panel.Tag.mInfo; Mark-Start $o } } catch {} }
        try { Tabs-Auto } catch {}
        try { Scoop-Tick } catch {}
        try { Tribe-Tick } catch {}
        if ($script:wantPvpSel) { $script:wantPvpSel = $false; try { $i = $script:panel.Tag.pList.SelectedIndices[0]; if ($i -lt $script:panel.Tag.pTgt.Items.Count) { $script:panel.Tag.pTgt.SelectedIndex = $i }; Pvp-Detail; $sx = Pvp-Sel; if ($sx) { Mark-Start ([pscustomobject]@{ ball_id = $sx.ball_id; name = $sx.pilot_name }) } } catch {} }
        if ($script:apprNext -and $script:pl.state -eq 'done') { $o = $script:apprNext; $script:apprNext = $null; $r = Pilot-Cmd 'fly_to' @{ ball_id = [string]$o.ball_id; distance = 2000; go_around = $true }; Say $(if ($r.ok) { "Flying the last stretch to $($o.name)" } else { "Couldn't fly to $($o.name): $(Cmd-Why $r)" }) 'Cyan' }
        if ($script:apprNext -and $script:pl.state -eq 'stopped') { $script:apprNext = $null }
        if ($script:wantEvade) { $tg = $script:wantEvade; $script:wantEvade = $null; try { $evW = Evade-Plan $tg.dest.target_id $tg.dest.name; if ($evW) { $script:evadeNext = $tg; $script:evadeFin = $evW; $script:wantTravel = @{ route = @(); dest = @{ m = $evW.side; name = "side point for $($tg.dest.name)"; sys = $tg.dest.sys } } } } catch { Say "Evade Locus: $_" 'Yellow' } }
        if ($script:evadeNext -and $script:pl.state -eq 'done' -and -not $script:wantTravel) { $tg = $script:evadeNext; $script:evadeNext = $null; $km = Short-Km; $ef = $script:evadeFin
            if ($km -gt 0 -and $ef -and $ef.tgt -and $ef.dir) { $sm = $km * 1000.0; $script:wantTravel = @{ route = @(); dest = @{ m = @(($ef.tgt[0] - $ef.dir[0] * $sm), ($ef.tgt[1] - $ef.dir[1] * $sm), ($ef.tgt[2] - $ef.dir[2] * $sm)); name = "$km km short of $($tg.dest.name)"; sys = $tg.dest.sys } } }
            else { $script:wantTravel = $tg }
            Say "Evade Locus: now casting into $($tg.dest.name) from the side" 'Cyan' }
        if ($script:wantShort) { $tg = $script:wantShort; $script:wantShort = $null; try { $pt = Short-Point $tg.dest.target_id $tg.dest.name (Short-Km); if ($pt) { $script:wantTravel = @{ route = @(); dest = @{ m = $pt; name = "$(Short-Km) km short of $($tg.dest.name)"; sys = $tg.dest.sys } } } elseif ($null -ne $pt) { } } catch { Say "Stop short: $_" 'Yellow' } }
        if ($script:evadeNext -and $script:pl.state -in @('stopped', 'error')) { $script:evadeNext = $null }
        if ($script:wantTravel) { $b = $script:wantTravel; $script:wantTravel = $null; Travel-Start $b }
        if ($script:wantStep) { $w = $script:wantStep; $script:wantStep = $null; Step-Run $w }
        if ($script:wantMine) { $b = $script:wantMine; $script:wantMine = $null; Mine-Start $b }
        if ($script:wantDeliver) { $b = $script:wantDeliver; $script:wantDeliver = $null; Deliver-Start $b }
        if ($script:wantRefresh) { $script:wantRefresh = $false; $lastLight = Get-Date; Say 'Update asked for on the map: reading now' 'Cyan'; Refresh }
        if ($script:pl.state -in $Busy) { Pilot-Step }
    } catch { Say "Explore/travel/update step failed: $_" 'Yellow'; if ($script:pl.state -in $Busy -and $script:pl.state -ne 'pairing') { Pilot-Halt "an error: $_" } }
    # game events
    if ($script:ev) {
        while ($script:evTask -and $script:evTask.IsCompleted) {
            $line = $null; try { $line = $script:evTask.Result } catch {}
            if ($null -eq $line) {
                $err = ''; try { if ($script:evErr.IsCompleted) { $err = $script:evErr.Result } } catch {}
                Say "The event stream stopped. $($err.Trim()) (trying again in a minute; reading every minute meanwhile)" 'Yellow'
                $script:ev = $null; $script:evTask = $null; $script:evRetry = (Get-Date).AddSeconds(60); break
            }
            $script:evTask = $script:ev.StandardOutput.ReadLineAsync()
            if (-not $line.Trim()) { continue }
            if ($line -notmatch '"event"\s*:\s*"object_(added|removed)"') { try { [System.IO.File]::AppendAllText($logFile, $line + "`n", (New-Object System.Text.UTF8Encoding($false))) } catch {} }
            $m = $null; try { $m = $line | ConvertFrom-Json } catch {}
            $name = if ($m) { Event-Name $m } else { '?' }
            # things appearing and vanishing nearby (passing ships, wrecks, containers) happen constantly: counted, nothing else
            if ($name -in @('object_added', 'object_removed')) { $script:noise++; continue }
            [void]$script:events.Add([ordered]@{ at = (Get-Date).ToString('HH:mm:ss'); name = $name })
            while ($script:events.Count -gt 40) { $script:events.RemoveAt(0) }
            Say "Event: $name" 'Magenta'
            if ($name -eq 'cast_arrived') { $script:plArrived = $true }
            if ($name -eq 'industry_job_ready') { $script:indDue = $true }
            if ($name -in @('scan_finished', 'came_to_rest', 'warp_finished', 'jumped', 'cast_arrived')) { $script:rockDue = $true }   # rocks worth reading again
            if ($Triggers.ContainsKey($name)) { $t = (Get-Date).AddSeconds($Triggers[$name]); if (-not $due -or $t -lt $due) { $due = $t } }
            Publish
        }
    } elseif ((Get-Date) -gt $script:evRetry) { $script:evRetry = (Get-Date).AddSeconds(60); Start-Events }
    # reading again: after an event, every minute for ship and cargo, every 10 minutes for everything
    $now = Get-Date
    try {
        if ($script:pl.state -in @('next', 'moving', 'reading')) { $due = $null; $lastLight = $now }
        elseif ($due -and $now -ge $due) { $due = $null; $lastLight = $now; Refresh }
        elseif (($now - $lastFull).TotalMinutes -ge 10) { $lastFull = $now; $lastLight = $now; Refresh -All }
        elseif (($now - $lastLight).TotalSeconds -ge 60) { $lastLight = $now; Refresh }
    } catch { Say "A read failed: $_ (trying again shortly)" 'Yellow'; Stop-Mcp }
    Start-Sleep -Milliseconds 100
}
# the panel was closed: stop the pilot, close the companions (the job closes any left) and the port
try { if ($script:pl.state -in $Busy) { Pilot-Halt 'EFP Link was closed' } } catch {}
try { Stop-Mcp } catch {}
try { $listener.Stop() } catch {}
exit 0
