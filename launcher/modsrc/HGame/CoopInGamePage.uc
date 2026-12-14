//================================================================================
// CoopInGamePage - injected into the in-game (ESC) menu: in a co-op session
// two round buttons on the right, "Unstuck" and "To <partner>"
// (CoopManager). Their names show at the bottom like the other buttons';
// a running cooldown is shown on the icon.
//================================================================================

class CoopInGamePage injects FEInGamePage;

#exec Texture Import File=Textures\CoopIconUnstuck.png GROUP=Icons Name=CoopIconUnstuck COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconFriend.png GROUP=Icons Name=CoopIconFriend COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconUnstuckOff.png GROUP=Icons Name=CoopIconUnstuckOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914
#exec Texture Import File=Textures\CoopIconFriendOff.png GROUP=Icons Name=CoopIconFriendOff COMPRESSION=3 UPSCALE=1 Mips=0 Flags=536870914

var HGameButton CoopUnstuckButton;
var HGameButton CoopFriendButton;
var Texture CoopIconOn[2], CoopIconOff[2];

function Created()
{
    Super.Created();
    CoopIconOn[0] = Texture(DynamicLoadObject("HGame.Icons.CoopIconUnstuck", class'Texture'));
    CoopIconOff[0] = Texture(DynamicLoadObject("HGame.Icons.CoopIconUnstuckOff", class'Texture'));
    CoopIconOn[1] = Texture(DynamicLoadObject("HGame.Icons.CoopIconFriend", class'Texture'));
    CoopIconOff[1] = Texture(DynamicLoadObject("HGame.Icons.CoopIconFriendOff", class'Texture'));
    CoopUnstuckButton = CreateCoopButton(150.0);
    CoopFriendButton = CreateCoopButton(232.0);
}

function HGameButton CreateCoopButton(float Y)
{
    local HGameButton b;

    b = HGameButton(CreateAlignedControl(class'HGameButton', 552.0, Y, 64.0, 64.0,, AT_Right));
    b.DownSound = soundBottomClick;
    b.HideWindow();
    return b;
}

function CoopManager CoopMgr()
{
    local harry h;

    h = harry(Root.Console.Viewport.Actor);
    if (h == None)
        return None;
    return h.GetCoop();
}

// The game is paused while the menu is open: the cooldown counts on here
// in real time.
function Tick(float Delta)
{
    local CoopManager m;

    Super.Tick(Delta);
    m = CoopMgr();
    if (m != None && m.Level.Pauser != "")
        m.CoolDown(Delta);
}

// Shown only in co-op; grey while on cooldown; texts in the launcher
// language, the tooltip at the bottom kept up to date.
function BeforePaint(Canvas C, float X, float Y)
{
    local CoopManager m;
    local bool bCool;

    m = CoopMgr();
    bCool = m != None && m.UnstuckCooldownLeft() > 0;
    if (m != None && m.MenuShowUnstuck())
    {
        SetCoopButton(CoopUnstuckButton, 0, bCool, m.UnstuckTip(m.UnstuckButtonText$" - "$m.UnstuckTipText));
        CoopUnstuckButton.ShowWindow();
    }
    else
        CoopUnstuckButton.HideWindow();
    if (m != None && m.MenuShowToFriend())
    {
        SetCoopButton(CoopFriendButton, 1, bCool, m.UnstuckTip(m.StrReplace(m.ToFriendTipText, "{name}", m.RemoteName)));
        CoopFriendButton.ShowWindow();
    }
    else
        CoopFriendButton.HideWindow();
    Super.BeforePaint(C, X, Y);
}

function SetCoopButton(HGameButton b, int i, bool bCool, string tip)
{
    if (bCool)
        b.UpTexture = CoopIconOff[i];
    else
        b.UpTexture = CoopIconOn[i];
    b.OverTexture = b.UpTexture;
    b.DownTexture = b.UpTexture;
    b.ToolTipString = tip;
    if (CurrRollover.Button == b)
        ToolTip(tip);
}

// Cooldown seconds on the icons, like the counts on the top icons.
function PaintCountText(Canvas Canvas, float fScaleFactor)
{
    local CoopManager m;
    local int n;

    Super.PaintCountText(Canvas, fScaleFactor);
    m = CoopMgr();
    if (m == None)
        return;
    n = m.UnstuckCooldownLeft();
    if (n <= 0)
        return;
    if (CoopUnstuckButton.bWindowVisible)
        DrawCount(Canvas, fScaleFactor, CoopUnstuckButton.WinLeft, CoopUnstuckButton.WinTop, string(n)$"s");
    if (CoopFriendButton.bWindowVisible)
        DrawCount(Canvas, fScaleFactor, CoopFriendButton.WinLeft, CoopFriendButton.WinTop, string(n)$"s");
}

function Notify(UWindowDialogControl C, byte E)
{
    local CoopManager m;

    if (C == CoopUnstuckButton || C == CoopFriendButton)
    {
        if (E == DE_Click)
        {
            m = CoopMgr();
            if (m != None && m.UnstuckCooldownLeft() > 0)
                return;   // grey: nothing happens, the menu stays open
            if (m != None)
                m.MenuRequest(C == CoopFriendButton);
            FEBook(book).CloseBook();   // it happens once the game runs again
            return;
        }
        if (E == DE_MouseEnter)
        {
            SetRollover(HGameButton(C), None, soundBottomRO, False);
            ToolTip(HGameButton(C).ToolTipString);
        }
        else if (E == DE_MouseLeave)
            ClearRollover();
    }
    Super.Notify(C, E);
}
