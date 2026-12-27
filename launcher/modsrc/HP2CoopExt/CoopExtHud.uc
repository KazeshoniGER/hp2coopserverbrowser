//================================================================================
// CoopExtHud - our HUD parts, drawn through the CoopExt.DrawHud hook of
// HGame.CoopHud: our name next to our bolts, the partner's health bolts with
// name, the unconscious / revive / cutscene hints and the skip vote.
//================================================================================

class CoopExtHud extends Object
  config(HP2Coop);

var HPHud Hud;
// From the launcher: a Windows font for languages the game's own fonts
// cannot show (Chinese). Empty: the game's fonts.
var config string NativeFont;
var Font NativeBig, NativeMed, NativeSmall, NativeTiny;
var baseConsole FontConsole;   // the console whose fonts we set
var Texture BoltBorder, BoltInside;

// Our messages ("... revived you", "Connected with ...") in the middle of
// the screen: the newest two, 4 s each (game time).
const MSG_TIME = 4.0;
var string Msg[2];
var float MsgAt[2];

function Draw(Canvas Canvas, HPHud h, CoopManager mgr)
{
    Hud = h;
    if (Hud == None || mgr == None)
        return;
    // Same conditions as the game's own HUD: hidden in cutscenes and menus.
    if (!Hud.bHideHud && !Hud.bCutSceneMode
        && (Hud.managerCutScene == None || !Hud.managerCutScene.bBothBordersActive)
        && !PartnerHudMenuOpen())
    {
        // Flying car and broom: the game shows no health of your own,
        // so the partner's is left out as well.
        if (mgr.bConnected && mgr.Player != None
            && !mgr.Player.IsA('FlyingCarHarry') && !mgr.Player.IsA('BroomHarry'))
            DrawPartnerHealth(Canvas, mgr);
        DrawReviveInfo(Canvas, mgr);   // also while the partner is away
    }
    if (mgr.bConnected && Hud.bCutSceneMode && !PartnerHudMenuOpen())
        DrawSkipVote(Canvas, mgr);
    if (!PartnerHudMenuOpen())
        DrawMessages(Canvas, mgr);
    Hud = None;   // no actor reference kept between frames
}

// HP2 Coop Launcher: names and the partner's health. Geometry follows the
// game's StatusItemHealth: bolts at x = 5*f (+4:3 offset), y = 4*f, each
// 64*f big and 21*f apart, f = SizeX/640 * 4:3 correction. Our name goes
// next to our own bolts; the partner gets a 60% bolt row below, with name.
function Font CoopFont(Canvas Canvas)
{
    local baseConsole con;

    if (PlayerPawn(Hud.Owner) == None || PlayerPawn(Hud.Owner).Player == None)
        return None;
    con = baseConsole(PlayerPawn(Hud.Owner).Player.Console);
    if (con == None)
        return None;
    UseNativeFont(con);
    if (Canvas.SizeX <= 640)
        return con.LocalMedFont;
    return con.LocalBigFont;
}

// With NativeFont set, the console's text fonts become that Windows font
// (as the game does for its own Asian versions), so our texts and the menu
// tooltips can show every letter. Once per console; on failure the game's
// fonts stay.
function UseNativeFont(baseConsole con)
{
    if (NativeFont == "" || con == FontConsole)
        return;
    FontConsole = con;
    NativeBig = con.CreateNativeFont(NativeFont, 24);
    NativeMed = con.CreateNativeFont(NativeFont, 18);
    NativeSmall = con.CreateNativeFont(NativeFont, 14);
    NativeTiny = con.CreateNativeFont(NativeFont, 12);
    if (NativeBig == None || NativeMed == None || NativeSmall == None || NativeTiny == None)
    {
        log("[HP2Coop] font "$NativeFont$" not available, keeping the game's fonts");
        return;
    }
    con.LocalBigFont = NativeBig;
    con.LocalMedFont = NativeMed;
    con.LocalSmallFont = NativeSmall;
    con.LocalTinyFont = NativeTiny;
    con.LocalIconMessageFont = NativeBig;
    log("[HP2Coop] using font "$NativeFont);
}

// The names beside the buttons of a sale.
function Font VoteFont(Canvas Canvas, HPHud h)
{
    local Font f;

    Hud = h;
    f = CoopFont(Canvas);
    Hud = None;
    return f;
}

function DrawCoopName(Canvas Canvas, string nm, float x, float yMid, Font f)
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

function DrawPartnerHealth(Canvas Canvas, CoopManager mgr)
{
    local Texture border, inside;
    local float hs, fs, pf, scaled, baseX, y0, x, fill, seg64, start64, draw64;
    local int icons, myIcons, i, remaining;
    local Font fnt;
    local Color saveColor;
    local byte saveStyle;

    if (BoltBorder == None)
        BoltBorder = Texture(DynamicLoadObject("HGame.Health.HP2HealthBorder", class'Texture'));
    if (BoltInside == None)
        BoltInside = Texture(DynamicLoadObject("HGame.Health.HP2HealthOrangeInside", class'Texture'));
    border = BoltBorder;
    inside = BoltInside;
    if (border == None || inside == None || Canvas.SizeY <= 0)
        return;
    saveColor = Canvas.DrawColor;
    saveStyle = Canvas.Style;
    fnt = CoopFont(Canvas);

    hs = (4.0 / 3.0) / (float(Canvas.SizeX) / float(Canvas.SizeY));
    fs = (Canvas.SizeX / 640.0) * hs;
    scaled = Canvas.SizeX + Hud.HUD4By3ScalePercent * (Canvas.SizeX * hs - Canvas.SizeX);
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

function DrawSkipVote(Canvas Canvas, CoopManager mgr)
{
    local string s, who;
    local float xl, yl;
    local Font f;
    local CoopExtSkip sk;
    local CoopExtCutscene cs;

    if (CoopExtMain(mgr.Ext) == None)
        return;
    sk = CoopExtMain(mgr.Ext).Skip;
    cs = CoopExtMain(mgr.Ext).Cut;
    f = CoopFont(Canvas);
    if (f == None || sk == None)
        return;
    // only we watch this one: skipping needs no vote
    if (cs != None && cs.ShownAlone())
    {
        if (cs.PartnerSawIt())
            s = cs.CutSeenText;
        else
            s = cs.CutAloneText;
        if (s == "")
            return;
        s = class'CoopManager'.static.StrReplace(s, "{name}", mgr.RemoteName);
    }
    else
    {
        if (sk.SkipVotes() == 0)
            return;
        if (sk.bSkipRemote)
            who = mgr.RemoteName;
        else
            who = class'CoopManager'.static.CleanName(mgr.PlayerName);
        s = sk.SkipVoteText;
        if (s == "")
            s = "{name} wants to skip the cutscene ({n}/2)";
        // {n} first: the name is inserted last, so it can never add placeholders.
        s = class'CoopManager'.static.StrReplace(s, "{n}", sk.SkipVotes());
        s = class'CoopManager'.static.StrReplace(s, "{name}", who);
        if (!sk.bSkipLocal && sk.SkipHintText != "")
            s = s $ " - " $ sk.SkipHintText;
    }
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
function DrawReviveInfo(Canvas Canvas, CoopManager mgr)
{
    local string s;
    local float xl, yl;
    local Font f;
    local CoopExtRevive rv;
    local CoopExtCutscene cs;
    local string nm;

    if (CoopExtMain(mgr.Ext) == None)
        return;
    nm = mgr.RemoteName;
    // the partner dropped out: only that (waiting / reconnecting)
    if (CoopExtMain(mgr.Ext).Rejoin.Waiting())
    {
        s = CoopExtMain(mgr.Ext).Rejoin.HintText();
        nm = CoopExtMain(mgr.Ext).Rejoin.PartnerName();
    }
    rv = CoopExtMain(mgr.Ext).Revive;
    cs = CoopExtMain(mgr.Ext).Cut;
    if (CoopExtMain(mgr.Ext).Rejoin.Waiting() || !mgr.bConnected)
        ;
    else if (CoopExtMain(mgr.Ext).Session.Paused())
        s = CoopExtMain(mgr.Ext).Session.PauseHint();
    else if (CoopExtMain(mgr.Ext).Match.HintText() != "")
        s = CoopExtMain(mgr.Ext).Match.HintText();
    else if (cs.Kept.BarrierCut != None && mgr.Level.TimeSeconds - cs.BarrierSince > 1.0)
        s = cs.CutBusyText;
    else if (mgr.bDowned && mgr.bAllowRevive)
        s = rv.DownSelfText;
    else if (mgr.bDowned)
        s = rv.DownSelfWaitText;
    else if (mgr.bRemoteDowned && rv.bReviveCharged && rv.IsReviveAiming())
        s = rv.ReviveReadyText;
    else if (mgr.bRemoteDowned && !rv.bReviveCharged && rv.ReviveCharge > 0)
        s = class'CoopManager'.static.StrReplace(rv.ReviveText, "{n}", rv.RevivePercent());
    else if (mgr.bRemoteDowned && mgr.bAllowRevive)
        s = rv.DownPartnerText;
    else if (mgr.bRemoteDowned)
        s = rv.DownPartnerWaitText;
    if (s == "")
        return;
    f = CoopFont(Canvas);
    if (f == None)
        return;
    // the name is inserted last, so it can never add placeholders
    s = class'CoopManager'.static.StrReplace(s, "{name}", nm);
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

function bool PartnerHudMenuOpen()
{
    local FEBook book;

    if (PlayerPawn(Hud.Owner) == None || PlayerPawn(Hud.Owner).Player == None)
        return true;
    if (HPConsole(PlayerPawn(Hud.Owner).Player.Console) == None)
        return false;
    book = HPConsole(PlayerPawn(Hud.Owner).Player.Console).menuBook;
    return book != None && book.bIsOpen;
}

function AddMessage(string s, float now)
{
    Msg[1] = Msg[0];
    MsgAt[1] = MsgAt[0];
    Msg[0] = s;
    MsgAt[0] = now;
}

function DrawMessages(Canvas Canvas, CoopManager mgr)
{
    local int i;
    local float xl, yl, y, age;
    local Font f;

    f = CoopFont(Canvas);
    if (f == None)
        return;
    Canvas.Font = f;
    y = Canvas.ClipY * 0.60;
    for (i = 0; i < 2; i++)
    {
        age = mgr.Level.TimeSeconds - MsgAt[i];
        if (Msg[i] == "" || age < 0 || age > MSG_TIME)
            continue;
        Canvas.StrLen(Msg[i], xl, yl);
        Canvas.DrawColor.R = 0;
        Canvas.DrawColor.G = 0;
        Canvas.DrawColor.B = 0;
        Canvas.SetPos((Canvas.ClipX - xl) / 2 + 1, y + 1);
        Canvas.DrawText(Msg[i], false);
        Canvas.DrawColor.R = 255;
        Canvas.DrawColor.G = 230;
        Canvas.DrawColor.B = 160;
        Canvas.SetPos((Canvas.ClipX - xl) / 2, y);
        Canvas.DrawText(Msg[i], false);
        y -= yl + 2;
    }
}

