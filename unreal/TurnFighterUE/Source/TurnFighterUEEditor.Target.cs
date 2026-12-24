using UnrealBuildTool;

public class TurnFighterUEEditorTarget : TargetRules
{
	public TurnFighterUEEditorTarget(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Editor;
		DefaultBuildSettings = BuildSettingsVersion.Latest;
		IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
		ExtraModuleNames.Add("TurnFighterUE");
	}
}
