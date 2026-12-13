//================================================================================
// DraconiaModels - imports the Draconia Malfoy model (HP2 Coop Launcher).
// The .psk and .bmp files are generated locally by make_draconia_custom.py;
// nothing from the game is shipped.
//================================================================================
class DraconiaModels extends Object;

// Draconia Malfoy, own model (make_draconia_custom.py): body, hair and
// uniform generated, head from the player's Draco made feminine; on Harry's
// skeleton so the robe bones swing with his animations.
#exec MESH MODELIMPORT MESH=skDraconia2Mesh MODELFILE=Models\skDraconia2.psk LODSTYLE=10
#exec TEXTURE IMPORT NAME=skDraconia2Tex0 FILE=Textures\skDraconia2Tex0.bmp GROUP=Skins
#exec TEXTURE IMPORT NAME=skDraconia2Tex1 FILE=Textures\skDraconia2Tex1.bmp GROUP=Skins
#exec TEXTURE IMPORT NAME=skDraconia2Tex2 FILE=Textures\skDraconia2Tex2.bmp GROUP=Skins
#exec TEXTURE IMPORT NAME=skDraconia2Tex3 FILE=Textures\skDraconia2Tex3.bmp GROUP=Skins
#exec TEXTURE IMPORT NAME=skDraconia2Tex4 FILE=Textures\skDraconia2Tex4.bmp GROUP=Skins
#exec MESHMAP SETTEXTURE MESHMAP=skDraconia2Mesh NUM=0 TEXTURE=skDraconia2Tex0
#exec MESHMAP SETTEXTURE MESHMAP=skDraconia2Mesh NUM=1 TEXTURE=skDraconia2Tex1
#exec MESHMAP SETTEXTURE MESHMAP=skDraconia2Mesh NUM=2 TEXTURE=skDraconia2Tex2
#exec MESHMAP SETTEXTURE MESHMAP=skDraconia2Mesh NUM=3 TEXTURE=skDraconia2Tex3
#exec MESHMAP SETTEXTURE MESHMAP=skDraconia2Mesh NUM=4 TEXTURE=skDraconia2Tex4
