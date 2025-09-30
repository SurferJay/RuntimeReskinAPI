// RuntimeReskinAPI.uc
class RuntimeReskinAPI extends Object config(RRALogMode);

/*================================================================================================================================================
	RuntimeReskinAPI by SurferJay
	Use Case: Need to reskin units @ runtime.
	When relevant units are spawned, this engine will evaluate the rules and apply the mapping of the winning one to the unit.

	HOW TO:
	Rules Provider:   When you want to reskin the passed-in unit, return true along with your outPriority.
	Mapping Provider: Return true and put the archetype path you want to use for the passed-in unit in the outArcPath.
	Registration:     Register your rules and mapping providers in your OPTC. See the sample code in the interfaces.

	To validate registration, use the RRAShowRulesProviders and/or RRAShowMappingProviders console commands ingame.
	To view logging related to the rules and mapping evaluations, for troubleshooting, use the RRASetLogMode 1 console command.

	See the documentation at the top of the 'RuntimeReskin[Rules/Mapping]InterfaceV1' classes for code examples.

	=============================================================================================================================================
	WORKFLOW MAPPING
	---------------------------------------------------------------------------------------------------------------------------------------------
	UNIQUE SCENARIOS             | TRIGGER POINT               => DESTINATION METHOD
	---------------------------------------------------------------------------------------------------------------------------------------------
	1. Start of Mission Units    | OnUnitBeginPlay             => RuntimeReskinAPI.ApplyFromEvent[OnUnitBeginPlay]
	2. Reinforcements/DropUnits  | OnUnitBeginPlay             => RuntimeReskinAPI.ApplyFromEvent[OnUnitBeginPlay]
	3. Enemy Reveals             | OnCreateCinematicPawn       => RuntimeReskinAPI.ApplyFromEvent[OnCreateCinematicPawn]
	4. Savegame Load Units       | OnLoadedSavedGameToTactical => RuntimeReskinAPI.ApplyFromEvent[RuntimeReskinAPI_OnLoadedSavedGameToTactical]
	5. Shell (Main Menu) Actors  | Shell Listener              => RuntimeReskinAPI.ApplyFromEvent[RuntimeReskinAPI_PseudoEvent_OnLoadedShell]
	6. Ad-Hoc Sweep              | Various Callers             => RuntimeReskinAPI.ApplyForAll
================================================================================================================================================*/

// Per-context idempotence flags (mission-scoped)
const UV_Applied_Vis  = 'RRA_Applied_Vis';
const UV_Applied_Cine = 'RRA_Applied_Cine';

// RRA logging controls
var config(RRALogMode) int  RRA_LogMode;      // 0 = off (default), 1 = on (runtime-togglable)
var config(RRALogMode) bool RRA_ForceLogging; // If true, forces logging on regardless of RRA_LogMode

// Event-shaped entrypoint; resolves unit + actor per eventId, then calls ApplyCore.
// No change-state creation; uses gameState only if handed in.
static final function ApplyFromEvent(Object eventData, Object eventSource, XComGameState gameState, name eventId) {

	LogRRA("====== RRA[ApplyFromEvent]: eventId: " $ string(eventId) $ ", gameState == none ? " $ (gameState == none ? "true" : "false") $ " ======");

	// Route tactical savegame load to bulk apply
	if (eventId == 'RuntimeReskinAPI_OnLoadedSavedGameToTactical') {
		ApplyForAll(gameState);
		return;
	}

	// Route main menu event to relevant function
	if (eventId == 'RuntimeReskinAPI_PseudoEvent_OnLoadedShell') {
		ApplyMainMenu(Actor(eventData));
		return;
	}

	// ApplyCore Args: context, unitState, targetActor, gameState, /*bUpdateStance=*/ false, overrideMode
	switch (eventId) {
		case 'OnCreateCinematicPawn': //XComGameState_Unit.uc:7917: `XEVENTMGR.TriggerEvent('OnCreateCinematicPawn', SpawnedPawn, self);
			ApplyCore('Cinematic', XComGameState_Unit(eventSource), Actor(eventData), gameState, false);

		case 'OnUnitBeginPlay': //XComGameState_Unit.uc:2363: EventManager.TriggerEvent( 'OnUnitBeginPlay', self, self, NewGameState );
			ApplyCore('Gameplay', XComGameState_Unit(eventData), XGUnit(XComGameState_Unit(eventData).GetVisualizer()).GetPawn(), gameState, false);
	}
}

// Adhoc-shaped entrypoint: loops history to process units wholesale
static final function ApplyForAll(optional XComGameState gameState) {
	local XComGameState_Unit unitState;
	local bool               bHadGameState;
	
	LogRRA("====================== RRA[ApplyForAll]: Starting executing... ======================");

	// Observe game state
	bHadGameState = gameState != none;
	if (gameState == none)
		gameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("RuntimeReskinAPI.ApplyForAll");

	// Loop history and process units
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', unitState) {
		if (unitState == none) continue;
		ApplyCore('Gameplay', unitState, XGUnit(unitState.FindOrCreateVisualizer()).GetPawn(), gameState, true);
	}

	// Submit change state if relevant (if we had gameState, we defer to its downstream submission)
	if (!bHadGameState)
		`XCOMGAME.GameRuleset.SubmitGameState(gameState);
		
	LogRRA("======================= RRA[ApplyForAll]: Finished executing ========================");
}

// Universal core: rules ? mappings ? swap (+ stance refresh)
static final private function bool ApplyCore(name context, XComGameState_Unit unitState, Actor targetActor, XComGameState gameState, optional bool bUpdateStance) {
    local string winningRulesClassPath, arcPath;
    local name   winningPkg, templateName;
    local int    priorApplied;
	local bool   bShouldApply;

    if (unitState == none || targetActor == none) return false;

    templateName = unitState.GetMyTemplateName();
    priorApplied = GetAppliedStatus(unitState, context);

	LogRRA("============= RRA[ApplyCore]: context: " $ string(context) $ ", templateName:" $ string(templateName) $ " =============");

    // 1) Rules (winner-takes-mapping model. -1=force skip, 0=normal, +1=force apply)
    bShouldApply = class'RuntimeReskinRegistry'.static.EvaluateRules(context, templateName, unitState, targetActor, gameState, winningRulesClassPath);
    if (!bShouldApply) {
		// Skip if we have not touched
		if (priorApplied == 0)
			return false;
			
        // Restore if we had applied earlier
		LogRRA("RRA[ApplyCore]: Restoring " $ string(templateName) $ " (no winning rule)");
        RestoreOriginalAppearance(unitState);

        if (bUpdateStance)
			UpdateStance(XGUnit(unitState.GetVisualizer()));

        SetAppliedStatus(unitState, gamestate, context, 0);
        return false;
    }

    winningPkg = class'RuntimeReskinRegistry'.static.GetPackageFromClassNameString(winningRulesClassPath);
	LogRRA("RRA[ApplyCore]: winningPkg: " $ string(winningPkg));

    // 2) Resolve arc (prefer winner’s package, then fallback)
    arcPath = class'RuntimeReskinRegistry'.static.ResolveArcWinningPackage(context, templateName, unitState, targetActor, gameState, winningPkg);
    if (Len(arcPath) == 0) {
        // No mapping ? skip if we have not touched
        if (priorApplied == 0)
			return false;
			
        // Restore if we had applied earlier
		LogRRA("RRA[ApplyCore]: Restoring " $ string(templateName) $ " (no arcPath for winning rule)");
        RestoreOriginalAppearance(unitState);

        if (bUpdateStance)
			UpdateStance(XGUnit(unitState.GetVisualizer()));
        
        SetAppliedStatus(unitState, gamestate, context, 0);
        return false;
    }
	
	LogRRA("RRA[ApplyCore]: arcPath: " $ arcPath);

    // 3) Apply to skeletal mesh
    if (!ApplyFromArc(unitState, targetActor, arcPath)) {
		LogRRA("RRA[ApplyCore]: Unable to apply arcPath " $ arcPath $ " to " $ string(templateName));
        return false;
	}

    // 4) Mark applied + optional stance refresh
    SetAppliedStatus(unitState, gamestate, context, 1);

    if (bUpdateStance)
			UpdateStance(XGUnit(unitState.GetVisualizer()));
	
	LogRRA("RRA[ApplyCore]: Reskinned " $ string(templateName));

    return true;
}

// Secondary stateless/pawnless core for pseudo-event fired from main menu (shell)
static final private function ApplyMainMenu(Actor targetActor) {
	local string                winningRulesClassPath, arcPath;
	local name                  templateName, winningPkg;
	local bool                  bShouldApply;
	local SkeletalMeshActor     skMeshActor;
	local SkeletalMeshComponent skMeshComp;

	// Normalize to a SkeletalMeshComponent for both classes
	skMeshActor = SkeletalMeshActor(targetActor);
	skMeshComp  = skMeshActor.SkeletalMeshComponent;

	// Ignore invalid actors
	if (skMeshActor == none || skMeshComp == none || skMeshComp.SkeletalMesh == none) return;

	// Get template name
	templateName = GetSkeletalMeshTemplateName(string(skMeshComp.SkeletalMesh));

	// Ignore irrelevant template names
	if (templateName == '') return;

	LogRRA("RRA[ApplyMainMenu]: Considering " $ string(templateName));

	// Reskin for winning rule                                      (context   , templateName, unitState, targetActor, gameState, winningRulesClassPath)
	bShouldApply = class'RuntimeReskinRegistry'.static.EvaluateRules('MainMenu', templateName, none     , targetActor, none     , winningRulesClassPath);
	if (!bShouldApply) {
		LogRRA("RRA[ApplyMainMenu]: No winning rule for" $ string(templateName));
		return;	
	}

	// Get winning rule's arcPath                                            (context   , templateName, unitState, targetActor, gameState, winningPkg)
	winningPkg = class'RuntimeReskinRegistry'.static.GetPackageFromClassNameString(winningRulesClassPath);
	arcPath    = class'RuntimeReskinRegistry'.static.ResolveArcWinningPackage('MainMenu', templateName, none     , targetActor, none     , winningPkg);

	// Validate arcPath
	if (Len(arcPath) == 0) {
		LogRRA("RRA[ApplyMainMenu]: No arcPath for winning " $ string(templateName) $ " rule");
		return;
	}

	// Reskin the skeletal mesh actor
	if (!ApplyFromArc(none, targetActor, arcPath))
		LogRRA("RRA[ApplyMainMenu]: Unable to apply arcPath " $ arcPath $ " to " $ string(templateName));
}

// -------------------------------------------------------------------------------------
// LOCAL HELPERS: extract mesh/materials from an archetype and apply to a live pawn.
// These are intentionally generic and self-contained for the demo.
// -------------------------------------------------------------------------------------

// Copies skeletal mesh + materials from an archetype path to a live actor's primary skel mesh. (Credit: Furudee)
static final private function bool ApplyFromArc(XComGameState_Unit unitState, Actor targetActor, string arcPath) {
	local SkeletalMesh				srcMesh;
	local array<MaterialInterface>	srcMats;
	local SkeletalMeshComponent		dstComp, srcComp;
    local XComUnitPawn              dstPawn;
	local int						i;

	if (!ExtractMeshAndMatsFromArc(arcPath, srcMesh, srcMats, srcComp)) {
		LogRRA("Extract failed for arc '" $ arcPath $ "'");
		return false;
	}

	dstComp = GetFirstSkeletalMeshComponent(targetActor);
	if (dstComp == none) {
		LogRRA("No SkeletalMeshComponent found on target actor " $ targetActor);
		return false;
	}

	// Apply skeletal mesh
	if (srcMesh != none)
		dstComp.SetSkeletalMesh(srcMesh);

	// Apply materials if provided; otherwise keep whatever the pawn already has.
	for (i = 0; i < srcMats.Length; ++i) {
		if (srcMats[i] != none)
			dstComp.SetMaterial(i, srcMats[i]);
	}

	// Apply animations
	if (srcComp != none && srcComp.AnimSets.Length > 0) {
		dstPawn = XComUnitPawn(targetActor);
		if (dstPawn != none) {
            //dstPawn.XComAddAnimSetsExternal(srcComp.AnimSets);
            //dstPawn.Mesh.UpdateAnimations();
            //dstPawn.Mesh.ForceSkelUpdate();

			// TODO: Figure out how to implement this. This current code causes the pawn to T-Pose.
			/*dstPawn.GetAnimTreeController().SetAllowNewAnimations(true);
			dstPawn.RestoreAnimSetsToDefault();
			//dstComp.AnimSets = srcComp.AnimSets;
			dstPawn.XComAddAnimSetsExternal(srcComp.AnimSets);
			dstPawn.UpdateAnimations();
			dstPawn.GetAnimTreeController().SetAllowNewAnimations(false);*/
		}
	}

	return true;
}

// Loads the archetype/object at arcPath and extracts a skeletal mesh + materials.
// Supports Actor archetypes (XCom*Pawn, SkeletalMeshActor), SkeletalMeshComponent, or SkeletalMesh.
static final private function bool ExtractMeshAndMatsFromArc(string arcPath, out SkeletalMesh outMesh, out array<MaterialInterface> outMats, out SkeletalMeshComponent outComp) {
	local Object				arcObj;
	local Actor					arcActor;
	local SkeletalMeshComponent	arcComp;
	local SkeletalMesh			arcMesh;

	outMesh = none;
	outMats.Length = 0;
	if (Len(arcPath) == 0) return false;

	arcObj = DynamicLoadObject(arcPath, class'Object', true);
	if (arcObj == none) return false;

	// Case 1: direct SkeletalMesh
	arcMesh = SkeletalMesh(arcObj);
	if (arcMesh != none) { outMesh = arcMesh; return true; }

	// Case 2: SkeletalMeshComponent
	arcComp = SkeletalMeshComponent(arcObj);
	if (arcComp != none) {
		outMesh = arcComp.SkeletalMesh;
		outMats = arcComp.Materials;
		outComp = arcComp;
		return (outMesh != none || outMats.Length > 0);
	}

	// Case 3: Actor archetype
	arcActor = Actor(arcObj);
	if (arcActor != none) {
		arcComp = GetFirstSkeletalMeshComponent(arcActor);
		if (arcComp != none) {
			outMesh = arcComp.SkeletalMesh;
			outMats = arcComp.Materials;
			outComp = arcComp;
			return (outMesh != none || outMats.Length > 0);
		}
	}
	return false;
}

// Replaces your existing GetFirstSkeletalMeshComponent (no private .Components access)
static final private function SkeletalMeshComponent GetFirstSkeletalMeshComponent(Actor anyActor) {
	local XComUnitPawn		unitPawn;
	local SkeletalMeshActor	smActor;

	if (anyActor == none) return none;

	// Most gameplay/cinematic archetypes you load are XComUnitPawn with a primary Mesh.
	unitPawn = XComUnitPawn(anyActor);
	if (unitPawn != none && unitPawn.Mesh != none) return unitPawn.Mesh;

	// Generic skeletal mesh archetype.
	smActor = SkeletalMeshActor(anyActor);
	if (smActor != none && smActor.SkeletalMeshComponent != none) return smActor.SkeletalMeshComponent;

	// Unknown actor type — no safe way to enumerate private components here.
	return none;
}

// Returns the template-selected archetype for this unit (gender-aware when available).
static final private function string GetOriginalArcForUnit(XComGameState_Unit unitState) {
	local X2CharacterTemplateManager	mgr;
	local array<X2DataTemplate>			datas;
	local X2DataTemplate				dt;
	local X2CharacterTemplate			tmpl;
	local int							idx;
	local string                        realArcStr;

	if (unitState == none) return "";

	// Prefer official method
	realArcStr = unitState.GetMyTemplate().GetPawnArchetypeString(unitState);
	if (realArcStr != "") return realArcStr;

	// Begin fallback method
	mgr = class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager();
	datas.Length = 0;
	mgr.FindDataTemplateAllDifficulties(unitState.GetMyTemplateName(), datas);

	foreach datas(dt) {
		tmpl = X2CharacterTemplate(dt);
		if (tmpl == none) continue;

		// Select from strPawnArchetypes using the stored appearance gender when possible.
		// kAppearance.iGender: 1=Female, 2=Male, 0=Neutral
		if (tmpl.strPawnArchetypes.Length > 0) {
			idx = unitState.kAppearance.iGender - 1;	// map 1?0, 2?1; 0?-1 (invalid)
			if (idx >= 0 && idx < tmpl.strPawnArchetypes.Length) return tmpl.strPawnArchetypes[idx];
			return tmpl.strPawnArchetypes[0];			// neutral or out-of-range ? first entry
		}
	}
	return "";
}

// Restores the pawn's original mesh/materials from its template-selected archetype.
static final private function RestoreOriginalAppearance(XComGameState_Unit unitState) {
    local XGUnit       viz;
    local XComUnitPawn pawn;
    local string       arcPath;

    if (unitState == none) return;

    viz  = XGUnit(unitState.GetVisualizer());
    if (viz == none) return;

    pawn = viz.GetPawn();
    if (pawn == none) return;

    arcPath = GetOriginalArcForUnit(unitState);
    if (Len(arcPath) == 0) return;

    ApplyFromArc(unitState, pawn, arcPath);

    if (viz.IdleStateMachine != none)
        viz.IdleStateMachine.CheckForStanceUpdate();

	LogRRA("Restoring " $ string(unitState.GetMyTemplateName()) $ " with arc=" $ arcPath);
}

static final private function UpdateStance(XGUnit vis) {
	if (vis.IdleStateMachine != none)
		vis.IdleStateMachine.CheckForStanceUpdate();
}

static final private function name GetAppliedKey(name context) {
    return (context == 'Cinematic') ? UV_Applied_Cine : UV_Applied_Vis;
}

static final private function int GetAppliedStatus(XComGameState_Unit unitState, name context) {
    local UnitValue uv;
    if (unitState.GetUnitValue(GetAppliedKey(context), uv))
	    return (uv.fValue >= 0.5f) ? 1 : 0;
    return 0; // default: not applied
}

static final private function SetAppliedStatus(XComGameState_Unit unitState, XComGameState gameState, name context, int applied) {
	local XComGameState_Unit  unitWritable;

	if (unitState == none) return;
	unitWritable = XComGameState_Unit(gameState.ModifyStateObject(class'XComGameState_unit', unitState.ObjectID));
	if (unitWritable == none) return;
    unitWritable.SetUnitFloatValue(GetAppliedKey(context), float((applied != 0) ? 1 : 0), eCleanup_BeginTactical);
}

// Get the templateName for a skeletalMesh. From the main menu (shell), this is all we have to go by.
// Simple lookup. Can be made more elaborate if a use case arises. This is not really all that complicated.
// Define both the templates in the vanilla shells and any relevant templates from custom shells as they are provided
static private final function name GetSkeletalMeshTemplateName(string skeletalMeshStr) {
	if (skeletalMeshStr == "SM_AdvTrooper_M"  ) {return 'AdvTrooperM1';  }
	if (skeletalMeshStr == "SM_AdvCaptain_M"  ) {return 'AdvCaptainM1';  }
	if (skeletalMeshStr == "SM_Sectoid"       ) {return 'Sectoid';       }
	if (skeletalMeshStr == "SM_TheLost_A"     ) {return 'TheLost_A';     }
	if (skeletalMeshStr == "SM_TheLost_B"     ) {return 'TheLost_B';     }
	if (skeletalMeshStr == "SM_TheLost_C"     ) {return 'TheLost_C';     }
	if (skeletalMeshStr == "SM_TheLost_D"     ) {return 'TheLost_D';     }
	if (skeletalMeshStr == "SM_TheLost_Howler") {return 'TheLost_Howler';}
	return '';
}

// ---- Centralized logger -----------------------------------------------------
static final private function bool IsLoggingEnabled()
{
    // Force flag wins
    if (default.RRA_ForceLogging) return true;

    // Clamp to 0/1 in case of bad values
    return (Clamp(default.RRA_LogMode, 0, 1) == 1);
}

// Use this instead of raw `log(...)`
static final function LogRRA(coerce string Message, optional name LogSource)
{
    if (!IsLoggingEnabled()) return;

    if (LogSource == '') `log(Message,, 'RuntimeReskinAPI');
    else `log(Message,, LogSource);
}

defaultproperties {
    RRA_LogMode      = 0      // default: OFF until console toggled
    RRA_ForceLogging = false  // set true in INI to force logs always on
}