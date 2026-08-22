#SingleInstance Force
#Requires AutoHotkey v2.0

/*
┌───────────────────────────────────────────────┐
│        Hywell's DDA Tools (2026.08.22)        │
├───────────────────────────────────────────────┤
│  Make sure to change the settings below to    │
│  match your cofiguration.                     │
└───────────────────────────────────────────────┘
*/

; ======================================= Settings ======================================

; These keys need to be lowercase
ReadyKey := "g"
Ability1Key := "c"
Ability2Key := "d"

Hotkey("Alt & G",  (*) => RepeatReady())                    ; Alt + G             Auto Ready Up
Hotkey("^!G", (*) => RepeatReady(true))                     ; Ctrl + Alt + G      Auto Force Ready Up (for multiplayer)
Hotkey("Alt & C",  (*) => RepeatAbility1(2 * 60 * 1000))    ; Alt + C             Tailored for Summoner
Hotkey("Alt & D",  (*) => RepeatAbility2(7200))             ; Alt + D
Hotkey("^!LButton", (*) => RepeatClick())                   ; Ctrl + Alt + Left Click

DiscordPing := "<@251458435554607114>"                      ; You can change this to @everyone if nobody else has access to your log channel
DiscordWebhookURL := "https://discord.com/api/webhooks/1517569283079798876/b6aQ4PlSFXv02pCU-3dUXQbLggp2CgnlKBifQnrB3ATy4xBzSO16_wnYTPDycprGoAh-"

; Path to your DDS.log. The settings below should usually not need to be changed
LogPath := "C:\Users\" A_UserName "\AppData\Local\DDS\Saved\Logs\DDS.log"
global LogFile := FileOpen(LogPath, "r")
LogFile.Seek(0, 2)                                          ; Do not change this line
SetTimer(MonitorLog, 1000)                                  ; comment this line out if you don't want Log file monitoring

; =================================== GUI Positioning ===================================

DDAWindow := "ahk_exe DDS-Win64-Shipping.exe"
if !DDAHwnd := WinExist(DDAWindow) {
    MsgBox "Could not detect DDA. Please open the game first."
    ExitApp
}
WinGetPos(&X, &Y, &W, &H, DDAWindow)

WindowStyle := WinGetStyle(DDAHwnd)
HasTitleBar := (WindowStyle & 0x00C00000)
TopMargin := HasTitleBar ? 33 : 3

; =================================== Helper Functions ==================================

CreateGUI(text, position := "x0 y0 NoActivate Hide") {
    MyGUI := Gui("+AlwaysOnTop -Caption +ToolWindow +Border +E0x20 +Owner" DDAHwnd)
    MyGUI.BackColor := "1E1E1E"
    MyGUI.SetFont("s12 w700", "Arial")
    MyGUI.AddText("cWhite Center vText", text)
    WinSetTransparent(255, MyGUI)
    MyGUI.Show(position)
    
    return MyGUI
}

; ID is required to maintain separate states for each toggle
States := Map()
ToggleRepeat(ID, action, interval := 1000, ui?) {
    if (!States.Has(ID)) {
        States[ID] := false
    }

    States[ID] := !States[ID]

    action
    SetTimer(action, States[ID] ? interval : 0)
    if (IsSet(ui)) {
        States[ID] ? ui.Show("NoActivate") : ui.Hide()
    }
}

; ================================= Log File Functions ==================================
; Stops all macros on fail
; Shows Wave Number and Wave Timer
; Shows Map Info and Map Timer
; Sends logs to Discord

WaveCountGUI := CreateGUI("Wave ????", "x" (X + W - 210) " y" (Y + TopMargin) " NoActivate")
WaveTimerGUI := CreateGUI("00:00", "x" (X + W - 83) " y" (Y + TopMargin) " NoActivate")
MapInfoGUI := CreateGUI("================= Game info will be shown here =================", "x3 y" (Y + H - 45) " NoActivate")
MapTimerGUI := CreateGUI("00:00:00", "x580 y" (Y + H - 45) " NoActivate")

MonitorLog() {
    while !LogFile.AtEOF {
        LatestLine := LogFile.ReadLine()
        
        ; ============================= Map Info and Timer ==============================

        if InStr(LatestLine, "PreloadContentForURL") {
            global MapTime := 0
            MapInfo := GetMapInfo(LatestLine)
            MapInfoGUI["Text"].Value := MapInfo.Info
            WaveCountGUI["Text"].Value := "Wave " MapInfo.Wave
            if !InStr(MapInfo.Info, "Tavern") LogToDiscord("Started " MapInfo.Info)
            SetTimer(UpdateMapTimer, 1000)
        }

        if InStr(LatestLine, "PreSummaryPhase_1 has Started") {
            LogToDiscord("Completed " MapInfoGUI["Text"].Value " in " MapTimerGUI["Text"].Value)
            SetTimer(UpdateMapTimer, 0)
        }
    
        ; ============================ Wave Number and Timer ============================

        if InStr(LatestLine, "BossCombatPhase") OR InStr(LatestLine, "BossPhase") {
            WaveCountGUI["Text"].Value := "Boss Wave"
        }
        else if RegExMatch(LatestLine, "i)(?:Combat|Build)Phase.+?(\d+) has Started", &WaveMatch) {
            WaveCountGUI["Text"].Value := "Wave " WaveMatch[1] + 1
        }

        if RegExMatch(LatestLine, "i)(Boss)?CombatPhase.+?(\d+) has Started", &WaveMatch) OR RegExMatch(LatestLine, "i)(Boss)Phase_\d+ has Started", &WaveMatch) {
            global WaveTime := 0
            SetTimer(UpdateWaveTimer, 1000)
            WaveInfo := WaveMatch[1] ? "Boss Wave" : "Wave " WaveMatch[2] + 1
            LogToDiscord(WaveInfo " has started. (Previous wave time: " WaveTimerGUI["Text"].Value ")")
        }

        if RegExMatch(LatestLine, "i)CombatPhase.+ has Ended") {
            SetTimer(UpdateWaveTimer, 0)
        }

        ; =========================== Stop Ready Macro on Fail ==========================
        if (BuildFailed := InStr(LatestLine, "has been Aborted")) OR InStr(LatestLine, "BuildPhase_24 has Ended") {
            if States.Get("Ready", false) {
                RepeatReady()
                ControlSend("{Blind}{Ctrl Up}{" ReadyKey " Up}", , DDAWindow)
            }
            
            if BuildFailed {
                LogToDiscord(DiscordPing " your build has failed.")
            }
        }
    }
}

GetMapInfo(URL) {
    RegExMatch(URL, "i)Maps\/Game\/.+?_(.+?)\/.+Gamemode.(.+?)\?.+Difficulty.(.+?)\?.*HARDCORE=(TRUE|FALSE)\?RIFTMODE=(TRUE|FALSE)(?:\?Wave=(\d+))?", &Match)
    
    MapName := StrReplace(Match[1], "_", " ")
    GameMode := InStr(Match[2], "Mixed") ? "Mix Mode" : Match[2]
    Difficulty := Match[3]
    Hardcore := (Match[4] = "true") ? " | Hardcore" : ""
    Rifted := Match[5] = "true" ? " | Rifted" : ""
    
    return {
        Info: "[" GameMode "] " MapName " | " Difficulty Hardcore Rifted,
        Wave: Match[6]
    }
}

FormatStopwatch(elapsedTime) {
    hours := Format("{:02}", Floor(elapsedTime / 3600)) 
    mins := Format("{:02}", Floor((elapsedTime - hours * 3600) / 60))
    secs := Format("{:02}", Mod(elapsedTime, 60))
    return {
        hours: hours,
        mins: mins,
        secs: secs
    }
}

WaveTime := 0
UpdateWaveTimer() {
    global WaveTime
    time := FormatStopwatch(++WaveTime)
    WaveTimerGUI["Text"].Value := time.mins ":" time.secs
}

MapTime := 0
UpdateMapTimer() {
    global MapTime
    time := FormatStopwatch(++MapTime)
    MapTimerGUI["Text"].Value := time.hours ":" time.mins ":" time.secs
}

LogToDiscord(message) {
    jsonPayload := '{"content": "' message '"}'
    
    try {
        WebhookRequest := ComObject("WinHttp.WinHttpRequest.5.1")
        WebhookRequest.Open("POST", DiscordWebhookURL, false)
        WebhookRequest.SetRequestHeader("Content-Type", "application/json")
        WebhookRequest.Send(jsonPayload)
    } catch {
        ; Fail silently in case of an error
    }
}

; =============================== Hold ReadyKey repeatedly ==============================

ReadyGUI := CreateGUI("Ctrl G", "x3 y" (Y + TopMargin) " NoActivate Hide")

forceReady := false
HoldReady() {
    if (forceReady) {
        ControlSend("{Blind}{Ctrl Up}{" ReadyKey " Up}{Ctrl Down}{" ReadyKey " Down}", , DDAWindow)
    } else {
        ControlSend("{Blind}{" ReadyKey " Down}", , DDAWindow)
    }
}

RepeatReady(force := false) {
    global forceReady := force

    ReadyGUI["Text"].Value := (force ? "Ctrl G" : "G")
    ToggleRepeat("Ready", HoldReady, (force ? 3000 : 1000), ReadyGUI)

    ControlSend("{Blind}{Ctrl Up}{" ReadyKey " Up}", , DDAWindow)
}

; ============================= Use Ability1 on an interval =============================
; BUG GUI does not work properly due to delay

Ability1GUI := CreateGUI("1", "x85 y" (Y + TopMargin) " NoActivate Hide")

UseAbility1() {
    ControlSend("{Blind}" Ability1Key, , DDAWindow)
    Sleep(10000)
    ControlSend("{Blind}" Ability1Key, , DDAWindow)
}

RepeatAbility1(interval := 1000) {
    ControlSend("{Blind}" Ability1Key, , DDAWindow)
    Ability1GUI.Show("NoActivate")
    Sleep(interval)
    ToggleRepeat("Ability1", UseAbility1, interval, Ability1GUI)
}

; ============================= Use Ability2 on an interval =============================

Ability2GUI := CreateGUI("2", "x130 y" (Y + TopMargin) " NoActivate Hide")
UseAbility2 := ControlSend.Bind("{Blind}" Ability2Key, , DDAWindow)

RepeatAbility2(interval := 1000) {
    ToggleRepeat("Ability2", UseAbility2, interval, Ability2GUI)
}

; ============================== Left Click on an interval ==============================

ClickGUI := CreateGUI("C", "x175 y" (Y + TopMargin) "NoActivate Hide")

RepeatClick(interval := 100) {
    ToggleRepeat("Click", Click, interval, ClickGUI)
}