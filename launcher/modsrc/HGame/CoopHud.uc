//================================================================================
// CoopHud - injected into HPHud to draw co-op status / nametag strip.
//================================================================================

class CoopHud injects HPHud;

// HP2 Coop Launcher: names and the partner's health. Geometry follows the
// game's StatusItemHealth: bolts at x = 5*f (+4:3 offset), y = 4*f, each
// 64*f big and 21*f apart, f = SizeX/640 * 4:3 correction. Our name goes
// next to our own bolts; the partner gets a 60% bolt row below, with name.
simulated function Font CoopFont(Canvas Canvas)
{
    local baseConsole con;

    if (PlayerPawn(Owner) == None || PlayerPawn(Owner).Player == None)
        return None;
    con = baseConsole(PlayerPawn(Owner).Player.Console);
    if (con == None)
        return None;
    if (Canvas.SizeX <= 640)
        return con.LocalMedFont;
    return con.LocalBigFont;
}

simulated function DrawCoopName(Canvas Canvas, string nm, float x, float yMid, Font f)
{
    local float xl, yl;

    if (nm == "" || f == None)
        return;
    Canvas.Font = f;
    Canvas.StrLen(nm, xl, yl);
    Canvas.DrawColor.R = 0;
    Canvas.DrawColor.G = 0;
    Canvas.DrawColor.B = 0;
    Canvas.SetPos(x + 1, yMid - yl / 2 + 1);
    Canvas.DrawText(nm, false);
    Canvas.DrawColor.R = 255;
    Canvas.DrawColor.G = 230;
    Canvas.DrawColor.B = 160;
    Canvas.SetPos(x, yMid - yl / 2);
    Canvas.DrawText(nm, false);
}

simulated function DrawPartnerHealth(Canvas Canvas, CoopManager mgr)
{
    local Texture border, inside;
    local float hs, fs, pf, scaled, baseX, y0, x, fill, seg64, start64, draw64;
    local int icons, myIcons, i, remaining;
    local Font fnt;
    local Color saveColor;
    local byte saveStyle;

    border = Texture(DynamicLoadObject("HGame.Health.HP2HealthBorder", class'Texture'));
    inside = Texture(DynamicLoadObject("HGame.Health.HP2HealthOrangeInside", class'Texture'));
    if (border == None || inside == None || Canvas.SizeY <= 0)
        return;
    saveColor = Canvas.DrawColor;
    saveStyle = Canvas.Style;
    fnt = CoopFont(Canvas);

    hs = (4.0 / 3.0) / (float(Canvas.SizeX) / float(Canvas.SizeY));
    fs = (Canvas.SizeX / 640.0) * hs;
    scaled = Canvas.SizeX + HUD4By3ScalePercent * (Canvas.SizeX * hs - Canvas.SizeX);
    baseX = 0.5 * (Canvas.SizeX - scaled) + 5 * fs;

    // Our own name, right of our own bolts.
    myIcons = Clamp((mgr.MyHudHealth(true) + 99) / 100, 1, 10);
    DrawCoopName(Canvas, class'CoopManager'.static.CleanName(mgr.PlayerName),
        baseX + (myIcons - 1) * 21 * fs + 50 * fs, 4 * fs + 32 * fs, fnt);

    // Partner: smaller bolt row below ours.
    if (mgr.RHudHealth >= 0 && mgr.RHudHealthMax > 0)
    {
        pf = fs * 0.6;
        y0 = 4 * fs + 64 * fs + 2 * fs;
        icons = Clamp((mgr.RHudHealthMax + 99) / 100, 1, 10);
        remaining = Min(mgr.RHudHealth, mgr.RHudHealthMax);
        for (i = 0; i < icons; i++)
        {
            x = baseX + i * 21 * pf;
            fill = FClamp(float(remaining) / 100.0, 0.0, 1.0);
            remaining = Max(remaining - 100, 0);
            Canvas.DrawColor.R = 255;
            Canvas.DrawColor.G = 255;
            Canvas.DrawColor.B = 255;
            if (fill > 0)
            {
                // same inner area as the game: 1 px top, 11 px bottom of 64
                seg64 = fill * (64 - 12);
                start64 = 64 - 11 - seg64;
                draw64 = seg64 + 11;
                Canvas.SetPos(x, y0 + start64 * pf);
                Canvas.DrawTile(inside, 64 * pf, draw64 * pf, 0, start64 * inside.VSize / 64.0,
                    inside.USize, draw64 * inside.VSize / 64.0);
            }
            Canvas.SetPos(x, y0);
            Canvas.DrawTile(border, 64 * pf, 64 * pf, 0, 0, border.USize, border.VSize);
        }
        DrawCoopName(Canvas, mgr.RemoteName, baseX + (icons - 1) * 21 * pf + 50 * pf, y0 + 32 * pf, fnt);
    }
    Canvas.DrawColor = saveColor;
    Canvas.Style = saveStyle;
}

simulated function DrawSkipVote(Canvas Canvas, CoopManager mgr)
{
    local string s, who;
    local float xl, yl;
    local Font f;

    if (mgr.SkipVotes() == 0)
        return;
    f = CoopFont(Canvas);
    if (f == None)
        return;
    if (mgr.bSkipRemote)
        who = mgr.RemoteName;
    else
        who = class'CoopManager'.static.CleanName(mgr.PlayerName);
    s = mgr.SkipVoteText;
    if (s == "")
        s = "{name} wants to skip the cutscene ({n}/2)";
    // {n} first: the name is inserted last, so it can never add placeholders.
    s = class'CoopManager'.static.StrReplace(s, "{n}", mgr.SkipVotes());
    s = class'CoopManager'.static.StrReplace(s, "{name}", who);
    if (!mgr.bSkipLocal && mgr.SkipHintText != "")
        s = s $ " - " $ mgr.SkipHintText;
    Canvas.Font = f;
    Canvas.StrLen(s, xl, yl);
    Canvas.DrawColor.R = 0;
    Canvas.DrawColor.G = 0;
    Canvas.DrawColor.B = 0;
    Canvas.SetPos((Canvas.ClipX - xl) / 2 + 1, Canvas.ClipY * 0.80 + 1);
    Canvas.DrawText(s, false);
    Canvas.DrawColor.R = 255;
    Canvas.DrawColor.G = 230;
    Canvas.DrawColor.B = 160;
    Canvas.SetPos((Canvas.ClipX - xl) / 2, Canvas.ClipY * 0.80);
    Canvas.DrawText(s, false);
}

// Unconscious / revive hint in the middle of the screen.
simulated function DrawReviveInfo(Canvas Canvas, CoopManager mgr)
{
    local string s;
    local float xl, yl;
    local Font f;

    if (mgr.PendingCut != None)
        s = mgr.CutWaitSelfText;
    else if (mgr.bDowned && mgr.bAllowRevive)
        s = mgr.DownSelfText;
    else if (mgr.bDowned)
        s = mgr.DownSelfWaitText;
    else if (mgr.bRemoteDowned && mgr.bReviveCharged && mgr.IsReviveAiming())
        s = mgr.ReviveReadyText;
    else if (mgr.bRemoteDowned && !mgr.bReviveCharged && mgr.ReviveCharge > 0)
        s = class'CoopManager'.static.StrReplace(mgr.ReviveText, "{n}", mgr.RevivePercent());
    else if (mgr.bRemoteDowned && mgr.bAllowRevive)
        s = mgr.DownPartnerText;
    else if (mgr.bRemoteDowned)
        s = mgr.DownPartnerWaitText;
    else if (mgr.PartnerWaiting())
        s = mgr.CutWaitPartnerText;
    if (s == "")
        return;
    f = CoopFont(Canvas);
    if (f == None)
        return;
    // the name is inserted last, so it can never add placeholders
    s = class'CoopManager'.static.StrReplace(s, "{name}", mgr.RemoteName);
    Canvas.Font = f;
    Canvas.StrLen(s, xl, yl);
    Canvas.DrawColor.R = 0;
    Canvas.DrawColor.G = 0;
    Canvas.DrawColor.B = 0;
    Canvas.SetPos((Canvas.ClipX - xl) / 2 + 1, Canvas.ClipY * 0.70 + 1);
    Canvas.DrawText(s, false);
    Canvas.DrawColor.R = 255;
    Canvas.DrawColor.G = 230;
    Canvas.DrawColor.B = 160;
    Canvas.SetPos((Canvas.ClipX - xl) / 2, Canvas.ClipY * 0.70);
    Canvas.DrawText(s, false);
}

simulated function bool PartnerHudMenuOpen()
{
    local FEBook book;

    if (PlayerPawn(Owner) == None || PlayerPawn(Owner).Player == None)
        return true;
    if (HPConsole(PlayerPawn(Owner).Player.Console) == None)
        return false;
    book = HPConsole(PlayerPawn(Owner).Player.Console).menuBook;
    return book != None && book.bIsOpen;
}

simulated function PostRender(Canvas Canvas)
{
    local CoopManager mgr;
    local string line;

    Super.PostRender(Canvas);

    foreach AllActors(class'CoopManager', mgr)
        break;
    if (mgr == None)
        return;
    // Same conditions as the game's own HUD: hidden in cutscenes and menus.
    if (mgr.bConnected && !bHideHud && !bCutSceneMode
        && (managerCutScene == None || !managerCutScene.bBothBordersActive)
        && !PartnerHudMenuOpen())
    {
        DrawPartnerHealth(Canvas, mgr);
        DrawReviveInfo(Canvas, mgr);
    }
    if (mgr.bConnected && bCutSceneMode && !PartnerHudMenuOpen())
        DrawSkipVote(Canvas, mgr);
    if (!mgr.bShowDebug)
        return;

    Canvas.Font = Font'SmallFont';
    Canvas.DrawColor.R = 180;
    Canvas.DrawColor.G = 255;
    Canvas.DrawColor.B = 180;
    Canvas.SetPos(8, 8);

    if (mgr.bIsHost)
        line = "HP2Coop HOST";
    else
        line = "HP2Coop CLIENT";

    if (mgr.bConnected)
        line = line$" CONNECTED";
    else
        line = line$" WAITING";

    line = line$" peer="$mgr.RemoteName;
    if (mgr.RemoteMap != "")
        line = line$" @"$mgr.RemoteMap;
    if (mgr.Puppet != None && !mgr.Puppet.bHidden)
        line = line$" [VISIBLE]";
    line = line$" sent="$mgr.SentCount$" recv="$mgr.RecvCount;
    line = line$" ping~"$mgr.EstPingMs$"ms loss~"$mgr.EstLossPct$"%";
    Canvas.DrawText(line, false);
}
