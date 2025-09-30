// RuntimeReskinRegistry.uc
class RuntimeReskinRegistry extends Object config(RuntimeReskinAPI_InternalRuntime)
    dependson(RuntimeReskinMappingInterfaceV1, RuntimeReskinRulesInterfaceV1) abstract;

`define greyText(txt)  class'UIUtilities_Text'.static.GetColoredText(`txt, eUIState_Disabled)
`define greenText(txt) class'UIUtilities_Text'.static.GetColoredText(`txt, eUIState_Good)

/**
====================================================================================================
  RuntimeReskinAPI — RuntimeReskinRegistry
  Lean registry / dispatcher for reskin "rules" and "mappings" providers.

  Design:
    - Rules decide IF we reskin; the winning rules provider's PACKAGE is preferred when picking WHAT
      to apply (its mapping providers win ties by being considered first).
    - External mods register provider CLASSES (no instances/delegates).
    - Core flow in ApplyCore:
        * EvaluateRules() ? get override (-1/0/+1) and winning rules class path.
        * ResolveArcWinningPackage() ? prefer mappings from the winning rules PACKAGE.

  Determinism:
    - Priority wins; ties break by lexicographically smallest provider class name.

  INTERNAL RUNTIME REGISTRY
    - Uses a 'config' bucket ONLY to allow runtime writes to class-default arrays.
    - We do NOT save to disk and we do NOT ship an .ini for it. Subscribers must not edit any .ini.
====================================================================================================
*/

// ============================================================================
// Constants & Versioning
// ============================================================================
const API_VERSION_MAJOR   = 1;
const API_VERSION_MINOR   = 0;
const DEFAULT_PRIORITY    = 50;
const MAX_PROVIDERS       = 64;

// ============================================================================
// Storage (CONFIG so we can mutate class-default at runtime)
// We store fully qualified class names (e.g., "YourMod.YourMappingProvider").
// ============================================================================
var private config array<string> MappingProviderPathNames;
var private config array<string> RulesProviderPathNames;

// ============================================================================
// Public API — Registration
// ============================================================================
/** Register a rules provider; ONLY accepts a Class object. Validates by interface-casting an instance. */
static final function RegisterRulesProviderClass(class providerClass) {
    local string                        providerPath;
    local Object                        probe;
    local RuntimeReskinRulesInterfaceV1 asRulesV1;
	local RuntimeReskinRulesInterfaceV2 asRulesV2;
    local int                           i;

    if (providerClass == none) return;

    probe = new providerClass;
    if (probe == none) return;

	// Ensure provider is using our interface
	asRulesV2 = RuntimeReskinRulesInterfaceV2(probe);
    asRulesV1 = RuntimeReskinRulesInterfaceV1(probe);
    if (asRulesV2 == none && asRulesV1 == none) {
		class'RuntimeReskinAPI'.static.LogRRA("RRA[RegisterRulesProviderClass]: Ignored invalid interface " $ PathName(providerClass));
		return;
	}

    providerPath = PathName(providerClass); // "Pkg.Class"

    for (i = 0; i < default.RulesProviderPathNames.Length; ++i) {
        if (default.RulesProviderPathNames[i] == providerPath) {
            class'RuntimeReskinAPI'.static.LogRRA("RRA[RegisterRulesProviderClass]: Ignored duplicate providerPath " $ providerPath);
            return;
        }
    }

    if (default.RulesProviderPathNames.Length >= MAX_PROVIDERS) return;

    default.RulesProviderPathNames.AddItem(providerPath);
    class'RuntimeReskinAPI'.static.LogRRA("RRA[RegisterRulesProviderClass]: Registered providerPath " $ providerPath);
}

/** Register a mapping provider; ONLY accepts a Class object. Validates by interface-casting an instance. */
static final function RegisterMappingProviderClass(class providerClass) {
    local string                          providerPath;
    local Object                          probe;
    local RuntimeReskinMappingInterfaceV1 asMapV1;
	local RuntimeReskinMappingInterfaceV2 asMapV2;
    local int                             i;

    if (providerClass == none) return;

    probe = new providerClass;
    if (probe == none) return;
	
	// Ensure provider is using our interface
	asMapV2 = RuntimeReskinMappingInterfaceV2(probe);
	asMapV1 = RuntimeReskinMappingInterfaceV1(probe);
    if (asMapV2 == none && asMapV1 == none) {
		class'RuntimeReskinAPI'.static.LogRRA("RRA[RegisterMappingproviderClass]: Ignored invalid interface " $ PathName(providerClass));
		return;
	}

    providerPath = PathName(providerClass); // "Pkg.Class"

    for (i = 0; i < default.MappingProviderPathNames.Length; ++i) {
        if (default.MappingProviderPathNames[i] == providerPath) {
            class'RuntimeReskinAPI'.static.LogRRA("RRA[RegisterMappingproviderClass]: Ignored duplicate providerPath " $ providerPath);
            return;
        }
	}

    if (default.MappingProviderPathNames.Length >= MAX_PROVIDERS) return;

    default.MappingProviderPathNames.AddItem(providerPath);
    class'RuntimeReskinAPI'.static.LogRRA("RRA[RegisterMappingproviderClass]: Registered providerPath " $ providerPath);
}

// ============================================================================
// Public API — Dispatchers (used by RuntimeReskinAPI.ApplyCore)
// ============================================================================
/**
 * Evaluate rules and also return the winning rules provider class path ("Package.Class").
 * Return: -1=force skip, 0=normal, +1=force apply
 */
// Evaluates all registered Rules providers and returns whether any voted to apply.
// Chooses the winner by highest priority; if tied, breaks ties by provider class name (stable).
static final function bool EvaluateRules(name context, name templateName, XComGameState_Unit unitState, Actor targetActor, XComGameState gameState, out string outWinningProviderClassPath) {
    local int                           i, currentPriority, bestPriority;
    local string                        classPath, bestClassPath, bestClassName;
    local class                         tmpClass;
    local Object                        rulesObj;
    local RuntimeReskinRulesInterfaceV2 rulesIfV2;
    local RuntimeReskinRulesInterfaceV1 rulesIfV1;
    local bool                          votedApply, haveWinner;

    // reset outs
    outWinningProviderClassPath = "";

    // scan each registered rules provider class path
    for (i = 0; i < default.RulesProviderPathNames.Length; ++i) {
        classPath = UnwrapClassPath(default.RulesProviderPathNames[i]);
        if (Len(classPath) == 0) continue;

        // load the class object
        tmpClass = class(DynamicLoadObject(classPath, class'Class', /*MayFail=*/true));
        if (tmpClass == none) continue;

        // instantiate once
        rulesObj = new tmpClass;
        if (rulesObj == none) continue;

        // reset per-candidate priority; provider sets this
        currentPriority = 0;
		
        // Evaluate as applicable interface version
        rulesIfV2 = RuntimeReskinRulesInterfaceV2(rulesObj);
        rulesIfV1 = RuntimeReskinRulesInterfaceV1(rulesObj);
        if      (rulesIfV2 != none) votedApply = rulesIfV2.ShouldReskin(context, templateName, unitState, targetActor, gameState, currentPriority);
		else if (rulesIfV1 != none) votedApply = rulesIfV1.ShouldReskin(context, templateName, unitState,              gameState, currentPriority);
        else                        continue;

        // provider votes
        if (!votedApply) continue;

        // normalize priority: 0 means "use default"
        if (currentPriority == 0) currentPriority = DEFAULT_PRIORITY;

        // choose winner:
        // 1) higher priority wins
        // 2) if tie, smallest class name (lexicographic) wins to keep stable selection
        if (!haveWinner || (currentPriority > bestPriority) || (currentPriority == bestPriority && string(tmpClass.Name) < bestClassName)) {
            haveWinner   = true;
            bestPriority = currentPriority;
            bestClassName = string(tmpClass.Name);
			bestClassPath = classPath;
        }
    }

    if (!haveWinner) {
		class'RuntimeReskinAPI'.static.LogRRA("RRA[ResolveArcWinningPackage]: No rule wins for templateName " $ string(unitState.GetMyTemplateName()) $ " (rules:" $ string(default.RulesProviderPathNames.Length) $ ")");
		return false;
	}

    outWinningProviderClassPath = bestClassPath;
    return true;
}


/**
 * Resolve an archetype path from winningPkg (the rules winner).
 */
static final function string ResolveArcWinningPackage(name context, name templateName, XComGameState_Unit unitState, Actor targetActor, XComGameState gameState, name winningPkg) {
    local int    i;
    local name   currentPkg;
    local string winningArcPath;

	// Get the mapping for the winning package
    for (i = 0; i < default.MappingProviderPathNames.Length; ++i) {
		// Determine if is winning provider
        currentPkg = GetPackageFromClassNameString(default.MappingProviderPathNames[i]);
        if (currentPkg != winningPkg) continue;

		// Capture winning provider's arcPath
		if (ResolveFromProviderIndex(i, context, templateName, unitState, targetActor, gameState, winningArcPath))
			return winningArcPath;	
    }

	class'RuntimeReskinAPI'.static.LogRRA("RRA[ResolveArcWinningPackage]: Unable to find arcPath for templateName " $ string(templateName) $ " for winningPkg " $ string(winningPkg));
    return "";
}

// ============================================================================
// Internal helpers
// ============================================================================
// Attempts to resolve a mapping using the provider at MappingProviderPathNames[ProviderIndex].
// Returns true on success and fills outArcPath (non-empty).
static final function bool ResolveFromProviderIndex(int ProviderIndex, name context, name templateName, XComGameState_Unit unitState, Actor targetActor, XComGameState gameState, out string outArcPath) {
    local string                          classPath;
    local class                           tmpClass;
    local Object                          mapObj;
    local RuntimeReskinMappingInterfaceV2 mapIfV2;
    local RuntimeReskinMappingInterfaceV1 mapIfV1;
	local bool                            votedMap;

    // guard index
    if (ProviderIndex < 0 || ProviderIndex >= default.MappingProviderPathNames.Length) return false;
	
    // reset outs
    outArcPath           = "";

    classPath = UnwrapClassPath(default.MappingProviderPathNames[ProviderIndex]);
    if (Len(classPath) == 0) return false;

    // load class
    tmpClass = class(DynamicLoadObject(classPath, class'Class', /*MayFail=*/true));
    if (tmpClass == none) return false;

    // instantiate once
    mapObj = new tmpClass;
    if (mapObj == none)  return false;

    //  Evaluate as applicable interface version
    mapIfV2 = RuntimeReskinMappingInterfaceV2(mapObj);
    mapIfV1 = RuntimeReskinMappingInterfaceV1(mapObj);
	if      (mapIfV2 != none) votedMap = mapIfV2.ResolveMapping(context, templateName, unitState, targetActor, gameState, outArcPath);
	else if (mapIfV1 != none) votedMap = mapIfV1.ResolveMapping(context, templateName, unitState,                         outArcPath);
	else                      return false;
	
    // provider votes
	if (!votedMap) return false;

    // ignore unresolved arcPaths
    if (Len(outArcPath) == 0) return false;

    return true;
}

/** Returns the package part of "Package.Class" (or '' if unknown). */
static final function name GetPackageFromClassNameString(string classPath) {
    local int dot;
    dot = InStr(classPath, ".");
    if (dot > 0) return name(Left(classPath, dot));
    return '';
}

/** "Class'Pkg.Class'" ? "Pkg.Class"; already-plain stays plain. */
static final function string UnwrapClassPath(string classPath) {
    local int q, dot;
    // if it starts with "Class'" and contains a dot, strip Class' and trailing '
    if (Left(classPath, 6) ~= "Class'") {
        q = InStr(classPath, "'");
        dot = InStr(classPath, ".");
        if (dot > q && Right(classPath, 1) == "'")
            return Mid(classPath, q + 1, Len(classPath) - (q + 2));
    }
    return classPath;
}


// ============================================================================
// Public API — Utilities
// ============================================================================
static final function string GetApiVersion() {
    return (string(API_VERSION_MAJOR) $ "." $ string(API_VERSION_MINOR));
}

static final function name NormalizeContext(name context) {
    if (context == 'Cinematic') return 'Cinematic';
    return 'Gameplay';
}

// For console command: RRAShowRulesProviders
static final function RRAShowRulesProviders() {
    local array<string>    providerPaths;
    local int              i, count;
	local string           message;
    local TDialogueBoxData Dialog;

    providerPaths = default.RulesProviderPathNames;
    count         = providerPaths.Length;
	
	// Log statements & build message
    if (count == 0) {
		message = message $ `greyText("No rule providers are registered.");
        class'RuntimeReskinAPI'.static.LogRRA("RRA[RRAPrintRulesProviders]: none registered");
    } else {
		message  = `greyText("These are the registered rule providers.<br>");
		message = message $ `greyText("Total: ") $ `greenText(string(count));
		class'RuntimeReskinAPI'.static.LogRRA("RRA[RRAPrintRulesProviders]: count=" $ string(count));
		for (i = 0; i < count; ++i) {
			message = message $ "<br>   " $ `greyText(string(i+1) $ ".") $ `greenText(" " $ providerPaths[i]);
			class'RuntimeReskinAPI'.static.LogRRA("  [" $ string(i) $ "] " $ providerPaths[i]);
		}
	}

	// Show message
    Dialog.eType      = eDialog_Normal;
    Dialog.strTitle   = "RuntimeReskinAPI";
    Dialog.strText    = message;
    Dialog.strAccept  = "Close";
    `PRESBASE.UIRaiseDialog(Dialog);
}

// For console command: RRAShowMappingProviders
static final function RRAShowMappingProviders() {
    local array<string>    providerPaths;
    local int              i, count;
	local string           message;
    local TDialogueBoxData Dialog;

    providerPaths = default.MappingProviderPathNames;
    count         = providerPaths.Length;
	
	// Log statements & build message
    if (count == 0) {
		message = message $ `greyText("No mapping providers are registered.");
        class'RuntimeReskinAPI'.static.LogRRA("RRA[RRAPrintMappingProviders]: none registered");
    } else {
		message  = `greyText("These are the registered mapping providers.<br>");
		message = message $ `greyText("Total: ") $ `greenText(string(count));
		class'RuntimeReskinAPI'.static.LogRRA("RRA[RRAPrintMappingProviders]: count=" $ string(count));
		for (i = 0; i < count; ++i) {
			message = message $ "<br>   " $ `greyText(string(i+1) $ ".") $ `greenText(" " $ providerPaths[i]);
			class'RuntimeReskinAPI'.static.LogRRA("  [" $ string(i) $ "] " $ providerPaths[i]);
		}
	}

	// Show message
    Dialog.eType      = eDialog_Normal;
    Dialog.strTitle   = "RuntimeReskinAPI";
    Dialog.strText    = message;
    Dialog.strAccept  = "Close";
    `PRESBASE.UIRaiseDialog(Dialog);
}


defaultproperties {
}