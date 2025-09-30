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