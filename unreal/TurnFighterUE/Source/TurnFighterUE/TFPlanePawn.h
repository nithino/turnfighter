#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Pawn.h"

#include "TfFlight.h"
#include "TfModel.h"
#include "TfMouseAim.h"

#include "TFPlanePawn.generated.h"

class APlayerController;
class UCameraComponent;
class UProceduralMeshComponent;
class UTFData;

enum class ETFView : uint8
{
	Chase,
	Cockpit,
	Orbit
};

/** The player's aircraft: controls, flight model, moving 3D model and camera. */
UCLASS(Config = Game)
class ATFPlanePawn : public APawn
{
	GENERATED_BODY()

public:
	ATFPlanePawn();
	virtual void Tick(float DeltaSeconds) override;

	/** Degrees the aim point moves per unit of mouse movement. Set in DefaultGame.ini. */
	UPROPERTY(Config)
	float MouseSteerSpeed = 1.0f;

	// Read by the HUD
	const Tf::Flight& GetFlight() const { return Flight; }
	const Tf::PlaneSpec* GetSpec() const { return Flight.Spec; }
	bool IsMouseSteering() const { return bMouseSteer; }
	/** Points 2 km ahead of the plane, for the HUD markers. */
	FVector GetAimPoint() const;
	FVector GetNosePoint() const;
	FString GetMessage() const { return MessageTime > 0.0f ? Message : FString(); }
	bool ShowHelp() const { return bShowHelp; }

protected:
	virtual void BeginPlay() override;

private:
	void SelectPlane(int32 Index);
	void SpawnRunway();
	void SpawnAir();
	void AfterSpawn();
	void Say(const FString& Text);
	void SetQuality(int32 Level);
	void ReadButtons(APlayerController& PC);
	void ReadStick(APlayerController& PC, float DeltaSeconds);
	void StepPhysics(double Dt);
	void UpdateModel(float DeltaSeconds);
	void UpdateCamera(float DeltaSeconds);

	UPROPERTY()
	TObjectPtr<UCameraComponent> Camera;
	UPROPERTY()
	TArray<TObjectPtr<UProceduralMeshComponent>> PartMeshes;
	UPROPERTY()
	TObjectPtr<UTFData> Data;

	Tf::Flight Flight;
	Tf::MouseAim Aim;
	Tf::Weather Weather;
	Tf::Model Model;
	Tf::ModelPose Pose;
	std::vector<Tf::Xform> PartXforms;

	// The two latest physics states; the picture is drawn between them.
	Tf::Xform Previous, Current;
	double Leftover = 0.0;

	int32 PlaneIndex = 0;
	bool bMouseSteer = true, bShowHelp = true, bRefuelSaid = false;
	double StickPitch = 0.0, StickRoll = 0.0, StickYaw = 0.0;
	int32 QualityLevel = 4; // 0 = Light, for PCs without a graphics card

	ETFView View = ETFView::Chase;
	Tf::Xform Drawn;
	Tf::Vec3 ViewForward{0, 0, -1};
	double LookYaw = 0.0, LookPitch = 0.0, SinceLook = 0.0;
	double Zoom = 1.0, CockpitFov = 80.0;
	bool bLooking = false;

	FString Message;
	float MessageTime = 0.0f;
};
