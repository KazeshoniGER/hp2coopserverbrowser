//================================================================================
// CoopExtMenu - our round buttons beside the ESC menu in a co-op
// session: "Unstuck" and "To <partner>" (CoopExtUnstuck), "Back to the last
// save" (CoopExtLoadVote), "Quick save" (CoopExtSave), "I play" / "<partner> plays" at the start of
// a duel or Quidditch match (CoopExtMatch), and for a host
// whose partner dropped out "Play on alone" (CoopExtRejoin). On the left, for
// the host: "Finish the nearest task" (CoopExtSolve). Their names show
// at the bottom like the other buttons'; grey with the seconds left while
// on cooldown. The buttons are kept by the page (HGame.CoopInGamePage).
//================================================================================

class CoopExtMenu extends Object;

#exec Texture Import File=Textures\CoopIconUnstuck.png GROUP=Icons Name=CoopIconUnstuck COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconFriend.png GROUP=Icons Name=CoopIconFriend COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconUnstuckOff.png GROUP=Icons Name=CoopIconUnstuckOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconFriendOff.png GROUP=Icons Name=CoopIconFriendOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconLoad.png GROUP=Icons Name=CoopIconLoad COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconLoadOff.png GROUP=Icons Name=CoopIconLoadOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconAlone.png GROUP=Icons Name=CoopIconAlone COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914

#exec Texture Import File=Textures\CoopIconUnstuckOver.png GROUP=Icons Name=CoopIconUnstuckOver COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconFriendOver.png GROUP=Icons Name=CoopIconFriendOver COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconAloneOver.png GROUP=Icons Name=CoopIconAloneOver COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconLoadOver.png GROUP=Icons Name=CoopIconLoadOver COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconSave.png GROUP=Icons Name=CoopIconSave COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconSaveOff.png GROUP=Icons Name=CoopIconSaveOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconSaveOver.png GROUP=Icons Name=CoopIconSaveOver COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconSolve.png GROUP=Icons Name=CoopIconSolve COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconSolveOff.png GROUP=Icons Name=CoopIconSolveOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconSolveOver.png GROUP=Icons Name=CoopIconSolveOver COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914

const BTN_UNSTUCK = 0;
const BTN_FRIEND = 1;
const BTN_ALONE = 2;
const BTN_LOAD = 3;
const BTN_ME = 4;
const BTN_PARTNER = 5;
const BTN_SAVE = 6;
const BTN_SOLVE = 7;

var CoopManager Mgr;
var CoopExtUnstuck Unstuck;
var CoopExtRejoin Rejoin;
var CoopExtLoadVote LoadVote;
var CoopExtMatch Match;
var CoopExtSave Save;
var CoopExtSolve Solve;
var Texture IconOn[8], IconOff[8], IconOver[8];
var string KeyTags[2];         // " (F5)": the keys the player has set for quick save and quick load
var int KeyTagsAt;             // ... last shown at (wall clock)

function Init(CoopManager m, CoopExtUnstuck u)
{
    Mgr = m;
    Unstuck = u;
    IconOn[0] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconUnstuck", class'Texture'));
    IconOff[0] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconUnstuckOff", class'Texture'));
    IconOn[1] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconFriend", class'Texture'));
    IconOff[1] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconFriendOff", class'Texture'));
    IconOn[2] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconAlone", class'Texture'));
    IconOff[2] = IconOn[2];
    IconOn[3] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconLoad", class'Texture'));
    IconOff[3] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconLoadOff", class'Texture'));
    IconOver[0] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconUnstuckOver", class'Texture'));
    IconOver[1] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconFriendOver", class'Texture'));
    IconOver[2] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconAloneOver", class'Texture'));
    IconOver[3] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconLoadOver", class'Texture'));
    IconOn[6] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconSave", class'Texture'));
    IconOff[6] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconSaveOff", class'Texture'));
    IconOver[6] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconSaveOver", class'Texture'));
    IconOn[7] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconSolve", class'Texture'));
    IconOff[7] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconSolveOff", class'Texture'));
    IconOver[7] = Texture(DynamicLoadObject("HP2CoopExt.Icons.CoopIconSolveOver", class'Texture'));
    // who plays: one figure (me), the partner's figure
    IconOn[4] = IconOn[2];
    IconOff[4] = IconOn[2];
    IconOver[4] = IconOver[2];
    IconOn[5] = IconOn[1];
    IconOff[5] = IconOn[1];
    IconOver[5] = IconOver[1];
}

// Each time the page comes up: the keys can be changed in the options.
function ReadKeyTags()
{
    local int i;
    local string key, cmd;
    local bool bShown;

    bShown = KeyTagsAt != 0 && !Mgr.WallPassed(KeyTagsAt, 2);
    KeyTagsAt = Max(1, Mgr.WallSeconds());
    if (bShown)
        return;
    KeyTags[0] = "";
    KeyTags[1] = "";
    for (i = 0; i < 255; i++)
    {
        key = Mgr.Player.ConsoleCommand("KEYNAME "$i);
        if (key == "")
            continue;
        cmd = Caps(Mgr.Player.ConsoleCommand("KEYBINDING "$key));
        if (cmd == "")
            continue;
        key = " ("$Localize("all", "Key"$i, "M212Menu")$")";
        if (KeyTags[0] == "" && InStr(cmd, "QUICKSAVE") >= 0)
            KeyTags[0] = key;
        if (KeyTags[1] == "" && InStr(cmd, "QUICKLOAD") >= 0)
            KeyTags[1] = key;
    }
}

// The page lives as long as the menu book; the buttons are made once.
function HGameButton Button(FEInGamePage P, int i)
{
    local HGameButton b;

    if (P.CoopButton[i] != None)
        return P.CoopButton[i];
    b = HGameButton(P.CreateAlignedControl(class'HGameButton', 552.0, Top(i), 64.0, 64.0,, AT_Right));
    if (b == None)
        return None;
    b.DownSound = P.soundBottomClick;
    b.HideWindow();
    P.CoopButton[i] = b;
    return b;
}

// In the page's 640x480 units, in a column on the right: Unstuck, To
// partner, Last save (above the icons at the bottom). "Play on alone"
// and the two "who plays" buttons show only while Unstuck and To partner
// are hidden: their places. The upper one stands for the host in both games,
// so the same choice is at the same spot for both.
function float Top(int i)
{
    // (below both of them)
    if (i == BTN_ALONE && Match != None && Match.Choosing() && !Rejoin.Waiting())
        return 120.0 + 78.0 * 2;
    if (i == BTN_ALONE || (i == BTN_ME && Mgr.bIsHost) || (i == BTN_PARTNER && !Mgr.bIsHost))
        return 120.0;
    if (i == BTN_ME || i == BTN_PARTNER)
        return 120.0 + 78.0;
    if (i == BTN_LOAD || i == BTN_SAVE || i == BTN_SOLVE)
        return 120.0 + 78.0 * 2;
    return 120.0 + 78.0 * i;
}

// The page moves aligned controls again on every resize of the game
// window, and hidden ones miss some of it: the buttons drifted apart
// (minimised and back). Placed here before every paint instead, from the
// game's own Secrets button at the top right (552 vs. its 532, top 16).
function Place(FEInGamePage P, HGameButton b, int i)
{
    local float sx, sy;

    if (P.SecretsButton == None || P.SecretsButton.WinWidth <= 0)
        return;
    sx = P.SecretsButton.WinWidth / 64.0;
    sy = P.SecretsButton.WinHeight / 64.0;
    b.WinWidth = P.SecretsButton.WinWidth;
    b.WinHeight = P.SecretsButton.WinHeight;
    b.WinLeft = P.SecretsButton.WinLeft + (552.0 - 532.0) * sx;
    if (i == BTN_SAVE)   // left of "Last save"
        b.WinLeft = P.SecretsButton.WinLeft + (474.0 - 532.0) * sx;
    else if (i == BTN_SOLVE)   // at the left edge, whatever the screen's shape
        b.WinLeft = P.PotionsButton.WinLeft - 6.0 * sx;
    b.WinTop = P.SecretsButton.WinTop + (Top(i) - 16.0) * sy;
}

// The game is paused while the menu is open: the cooldown counts on here
// in real time.
function Tick(FEInGamePage P, float dt)
{
    if (Mgr.Level.Pauser != "")
        Unstuck.CoolDown(dt);
}

// Shown only in co-op; grey while on cooldown; the tooltip at the bottom
// kept up to date.
function BeforePaint(FEInGamePage P)
{
    local HGameButton b;
    local bool bCool, bWait, bChoose, bAway;

    bCool = Unstuck.UnstuckCooldownLeft() > 0;
    // waiting for a partner who dropped out: the game is paused, and their
    // place is from before they left - only "Play on alone"; the same while
    // a duel or Quidditch match holds the game (choosing, watching)
    bAway = Rejoin != None && Rejoin.Waiting();
    bWait = bAway || (Match != None && Match.Holds());
    bChoose = Match != None && Match.Choosing() && !bAway;
    b = Button(P, BTN_ME);
    if (b != None && bChoose)
    {
        SetButton(P, b, BTN_ME, false, Match.MatchMeText);
        if (Match.MyPick == 1)
            b.UpTexture = IconOver[BTN_ME];   // our choice stays lit
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
    b = Button(P, BTN_PARTNER);
    if (b != None && bChoose)
    {
        // the name is inserted last, so it can never add placeholders
        SetButton(P, b, BTN_PARTNER, false, Mgr.StrReplace(Match.MatchPartnerText, "{name}", Mgr.RemoteName));
        if (Match.MyPick == 2)
            b.UpTexture = IconOver[BTN_PARTNER];
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
    b = Button(P, BTN_UNSTUCK);
    if (b != None && !bWait && Unstuck.MenuShowUnstuck())
    {
        SetButton(P, b, 0, bCool, Unstuck.UnstuckTip(Unstuck.UnstuckButtonText$" - "$Unstuck.UnstuckTipText));
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
    b = Button(P, BTN_FRIEND);
    if (b != None && !bWait && Unstuck.MenuShowToFriend())
    {
        // the name is inserted last, so it can never add placeholders
        SetButton(P, b, 1, bCool, Unstuck.UnstuckTip(Mgr.StrReplace(Unstuck.ToFriendTipText, "{name}", Mgr.RemoteName)));
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
    b = Button(P, BTN_LOAD);
    if (b != None && !bAway && !(bChoose && Rejoin.MenuShowAlone()) && LoadVote != None && LoadVote.MenuShow())
    {
        ReadKeyTags();
        SetButton(P, b, 3, LoadVote.Greyed(), LoadVote.Tip(KeyTags[1]));
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
    b = Button(P, BTN_SAVE);
    if (b != None && !bWait && Mgr.bConnected)
    {
        ReadKeyTags();
        SetButton(P, b, BTN_SAVE, Save.QuickLeft() > 0 || !Save.QuickLikely(), Save.QuickButtonText$KeyTags[0]$" - "$Save.QuickTipText);
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
    b = Button(P, BTN_SOLVE);
    if (b != None && !bWait && Solve.MenuShow())
    {
        SetButton(P, b, BTN_SOLVE, Solve.Greyed(), Solve.Tip());
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
    b = Button(P, BTN_ALONE);
    if (b != None && Rejoin != None && Rejoin.MenuShowAlone())
    {
        SetButton(P, b, 2, false, Rejoin.AloneTip());
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
}

function SetButton(FEInGamePage P, HGameButton b, int i, bool bCool, string tip)
{
    Place(P, b, i);
    if (bCool)
    {
        b.UpTexture = IconOff[i];
        b.OverTexture = b.UpTexture;
    }
    else
    {
        b.UpTexture = IconOn[i];
        b.OverTexture = IconOver[i];   // larger and brighter under the mouse
    }
    b.DownTexture = b.UpTexture;
    b.ToolTipString = tip;
    if (P.CurrRollover.Button == b)
        P.ToolTip(tip);
}

// Who chose whom: the names beside the two buttons, ours and the partner's
// (drawn by CoopExtPages, over the page).
function PaintPicks(FEInGamePage P, CoopExtMouse W, Canvas C)
{
    local int theirs;

    if (Match == None || !Match.Choosing())
        return;
    if (Match.PeerPick == 1)
        theirs = BTN_PARTNER;
    else if (Match.PeerPick == 2)
        theirs = BTN_ME;
    if (Match.MyPick == 1)
        PaintPick(P, W, C, BTN_ME, Mgr.PlayerName, 0);
    else if (Match.MyPick == 2)
        PaintPick(P, W, C, BTN_PARTNER, Mgr.PlayerName, 0);
    if (theirs != 0 && Match.bPeerOpen)
        PaintPick(P, W, C, theirs, Mgr.RemoteName, 1);
}

function PaintPick(FEInGamePage P, CoopExtMouse W, Canvas C, int i, string nm, int line)
{
    local HGameButton b;
    local float x, y, tw, th;

    b = P.CoopButton[i];
    if (b == None || !b.bWindowVisible)
        return;
    W.TextSize(C, nm, tw, th);
    x = P.WinLeft + b.WinLeft - tw - 6;
    y = P.WinTop + b.WinTop + b.WinHeight / 2 + (line - 1) * th;
    CoopExtMain(Mgr.Ext).Pages.Label(W, C, nm, x, y);
}

// Cooldown seconds on the icons, like the counts on the top icons.
function PaintCount(FEInGamePage P, Canvas Canvas, float fScaleFactor)
{
    local int n, i;

    n = Unstuck.UnstuckCooldownLeft();
    if (n > 0)
        for (i = 0; i < 2; i++)
            if (P.CoopButton[i] != None && P.CoopButton[i].bWindowVisible)
                P.DrawCount(Canvas, fScaleFactor, P.CoopButton[i].WinLeft, P.CoopButton[i].WinTop, string(n)$"s");
    // the vote's seconds left, else its cooldown
    n = 0;
    if (LoadVote != None && P.CoopButton[BTN_LOAD] != None && P.CoopButton[BTN_LOAD].bWindowVisible)
    {
        n = LoadVote.VoteLeft();
        if (n <= 0)
            n = LoadVote.CooldownLeft();
    }
    if (n > 0)
        P.DrawCount(Canvas, fScaleFactor, P.CoopButton[BTN_LOAD].WinLeft, P.CoopButton[BTN_LOAD].WinTop, string(n)$"s");
    // the time left to choose who plays
    n = 0;
    if (Match != None)
        n = Match.ChooseLeft();
    if (n > 0)
        for (i = BTN_ME; i <= BTN_PARTNER; i++)
            if (P.CoopButton[i] != None && P.CoopButton[i].bWindowVisible)
                P.DrawCount(Canvas, fScaleFactor, P.CoopButton[i].WinLeft, P.CoopButton[i].WinTop, string(n)$"s");
}

function bool Notify(FEInGamePage P, UWindowDialogControl C, int Kind)
{
    if (C == None || (C != P.CoopButton[BTN_UNSTUCK] && C != P.CoopButton[BTN_FRIEND] && C != P.CoopButton[BTN_ALONE] && C != P.CoopButton[BTN_LOAD]
        && C != P.CoopButton[BTN_ME] && C != P.CoopButton[BTN_PARTNER] && C != P.CoopButton[BTN_SAVE] && C != P.CoopButton[BTN_SOLVE]))
        return false;
    if (Kind == 1 && (C == P.CoopButton[BTN_ME] || C == P.CoopButton[BTN_PARTNER]))
    {
        if (Match != None && C == P.CoopButton[BTN_ME])
            Match.Pick(1);
        else if (Match != None)
            Match.Pick(2);
        return true;   // (the menu stays: both see who chose what until it is decided)
    }
    if (Kind == 1 && C == P.CoopButton[BTN_LOAD])
    {
        if (LoadVote == None || LoadVote.Greyed() || (Rejoin != None && Rejoin.Waiting()))
            return true;   // grey: nothing happens, the menu stays open
        LoadVote.MenuRequest();
        FEBook(P.book).CloseBook();
        return true;
    }
    if (Kind == 1 && C == P.CoopButton[BTN_SOLVE])
    {
        if (Solve.Greyed())
            return true;
        Solve.MenuRequest();
        FEBook(P.book).CloseBook();
        return true;
    }
    if (Kind == 1 && C == P.CoopButton[BTN_SAVE])
    {
        if (Save.QuickLeft() > 0 || !Save.QuickPossible())
            return true;
        Save.QuickRequest();
        FEBook(P.book).CloseBook();
        return true;
    }
    if (Kind == 1 && C == P.CoopButton[BTN_ALONE])
    {
        if (Rejoin != None && Rejoin.MenuShowAlone())
            Rejoin.PlayAlone();
        FEBook(P.book).CloseBook();
        return true;
    }
    if (Kind == 1)   // click
    {
        if (Unstuck.UnstuckCooldownLeft() > 0 || (Rejoin != None && Rejoin.Waiting()))
            return true;   // grey: nothing happens, the menu stays open
        Unstuck.MenuRequest(C == P.CoopButton[BTN_FRIEND]);
        FEBook(P.book).CloseBook();   // it happens once the game runs again
        return true;
    }
    if (Kind == 2)   // mouse enter
    {
        P.SetRollover(HGameButton(C), None, P.soundBottomRO, False);
        P.ToolTip(HGameButton(C).ToolTipString);
    }
    else if (Kind == 3)   // mouse leave
        P.ClearRollover();
    return false;
}
