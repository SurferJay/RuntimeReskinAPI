// RuntimeReskinAPIShellListener.uc
class RuntimeReskinAPIShellListener extends UIScreenListener;

event OnInit(UIScreen Screen) {
	local SkeletalMeshActor    skMeshActor;
	local SkeletalMeshActorMAT skMeshActorMAT;

	// Ignore all screens except main menu
	if(UIShell(Screen) == none) return; // this captures UIShell and UIFinalShell

	// Evaluate main menu skeletal mesh actors
	foreach `GAMECORE.WorldInfo.AllActors(class'SkeletalMeshActor', skMeshActor )
		class'RuntimeReskinAPI'.static.ApplyFromEvent(skMeshActor, none, none, 'RuntimeReskinAPI_PseudoEvent_OnLoadedShell');
	foreach `GAMECORE.WorldInfo.AllActors(class'SkeletalMeshActorMAT', skMeshActorMAT)
		class'RuntimeReskinAPI'.static.ApplyFromEvent(skMeshActorMAT, none, none, 'RuntimeReskinAPI_PseudoEvent_OnLoadedShell');
}