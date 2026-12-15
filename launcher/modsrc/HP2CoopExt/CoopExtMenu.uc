//================================================================================
// CoopExtMenu - our round buttons on the right of the ESC menu in a co-op
// session: "Unstuck" and "To <partner>" (CoopExtUnstuck), and for a host
// whose partner dropped out "Play on alone" (CoopExtRejoin). Their names show
// at the bottom like the other buttons'; grey with the seconds left while
// on cooldown. The buttons are kept by the page (HGame.CoopInGamePage).
//================================================================================

class CoopExtMenu extends Object;

#exec Texture Import File=Textures\CoopIconUnstuck.png GROUP=Icons Name=CoopIconUnstuck COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconFriend.png GROUP=Icons Name=CoopIconFriend COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconUnstuckOff.png GROUP=Icons Name=CoopIconUnstuckOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconFriendOff.png GROUP=Icons Name=CoopIconFriendOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconAlone.png GROUP=Icons Name=CoopIconAlone COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914

const BTN_UNSTUCK = 0;
const BTN_FRIEND = 1;
const BTN_ALONE = 2;

var CoopManager Mgr;
var CoopExtUnstuck Unstuck;
var CoopExtRejoin Rejoin;
var Texture IconOn[3], IconOff[3];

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
}

// The page lives as long as the menu book; the buttons are made once.
function HGameButton Button(FEInGamePage P, int i)
{
    local HGameButton b;

    if (P.CoopButton[i] != None)
        return P.CoopButton[i];
    // "Play on alone" shows only while the other two are hidden: first place
    if (i == BTN_ALONE)
        b = HGameButton(P.CreateAlignedControl(class'HGameButton', 552.0, 150.0, 64.0, 64.0,, AT_Right));
    else
        b = HGameButton(P.CreateAlignedControl(class'HGameButton', 552.0, 150.0 + 82.0 * i, 64.0, 64.0,, AT_Right));
    if (b == None)
        return None;
    b.DownSound = P.soundBottomClick;
    b.HideWindow();
    P.CoopButton[i] = b;
    return b;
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
    local bool bCool, bWait;

    bCool = Unstuck.UnstuckCooldownLeft() > 0;
    // waiting for a partner who dropped out: the game is paused, and their
    // place is from before they left - only "Play on alone"
    bWait = Rejoin != None && Rejoin.Waiting();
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
    b = Button(P, BTN_ALONE);
    if (b != None && Rejoin != None && Rejoin.MenuShowAlone())
    {
        SetButton(P, b, 2, false, Rejoin.AloneButtonText$" - "$Rejoin.AloneTip());
        b.ShowWindow();
    }
    else if (b != None)
        b.HideWindow();
}

function SetButton(FEInGamePage P, HGameButton b, int i, bool bCool, string tip)
{
    if (bCool)
        b.UpTexture = IconOff[i];
    else
        b.UpTexture = IconOn[i];
    b.OverTexture = b.UpTexture;
    b.DownTexture = b.UpTexture;
    b.ToolTipString = tip;
    if (P.CurrRollover.Button == b)
        P.ToolTip(tip);
}

// Cooldown seconds on the icons, like the counts on the top icons.
function PaintCount(FEInGamePage P, Canvas Canvas, float fScaleFactor)
{
    local int n, i;

    n = Unstuck.UnstuckCooldownLeft();
    if (n <= 0)
        return;
    for (i = 0; i < 2; i++)
        if (P.CoopButton[i] != None && P.CoopButton[i].bWindowVisible)
            P.DrawCount(Canvas, fScaleFactor, P.CoopButton[i].WinLeft, P.CoopButton[i].WinTop, string(n)$"s");
}

function bool Notify(FEInGamePage P, UWindowDialogControl C, int Kind)
{
    if (C == None || (C != P.CoopButton[BTN_UNSTUCK] && C != P.CoopButton[BTN_FRIEND] && C != P.CoopButton[BTN_ALONE]))
        return false;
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
