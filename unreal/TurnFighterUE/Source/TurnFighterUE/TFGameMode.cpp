#include "TFGameMode.h"

#include "Engine/World.h"
#include "TFHud.h"
#include "TFPlanePawn.h"
#include "TFWorld.h"

ATFGameMode::ATFGameMode()
{
	DefaultPawnClass = ATFPlanePawn::StaticClass();
	HUDClass = ATFHud::StaticClass();
}

void ATFGameMode::StartPlay()
{
	GetWorld()->SpawnActor<ATFWorld>();
	Super::StartPlay();
}
