#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"

#include "TFGameMode.generated.h"

UCLASS()
class ATFGameMode : public AGameModeBase
{
	GENERATED_BODY()

public:
	ATFGameMode();
	virtual void StartPlay() override;
};
