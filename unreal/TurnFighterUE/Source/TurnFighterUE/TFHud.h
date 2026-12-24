#pragma once

#include "CoreMinimal.h"
#include "GameFramework/HUD.h"

#include "TFHud.generated.h"

class ATFPlanePawn;

/** Flight readouts, the mouse aim circle and the nose marker. */
UCLASS()
class ATFHud : public AHUD
{
	GENERATED_BODY()

public:
	virtual void DrawHUD() override;

private:
	void Text(const FString& S, float X, float Y, float Scale, const FLinearColor& Color, bool bCentre = false);
	void Circle(const FVector& Point, float Radius, const FLinearColor& Color);
	void Horizon(const ATFPlanePawn& Plane);

	float SmoothFps = 60.0f;
};
