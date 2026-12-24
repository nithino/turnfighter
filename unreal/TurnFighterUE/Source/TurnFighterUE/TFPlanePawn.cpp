#include "TFPlanePawn.h"

#include "Camera/CameraComponent.h"
#include "Engine/GameInstance.h"
#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"
#include "HAL/IConsoleManager.h"
#include "Misc/CommandLine.h"
#include "Misc/Parse.h"
#include "ProceduralMeshComponent.h"
#include "RHI.h"
#include "Scalability.h"
#include "TFData.h"

namespace
{
constexpr double PhysicsStep = 1.0 / 120.0;

Tf::Mat3 LookAlong(const Tf::Vec3& Forward, const Tf::Vec3& Up)
{
	Tf::Mat3 B;
	B.z = -Forward.Normalized();
	B.x = Up.Cross(B.z).Normalized();
	B.y = B.z.Cross(B.x);
	return B;
}

double KeyAxis(const APlayerController& PC, const FKey& Plus, const FKey& Plus2, const FKey& Minus, const FKey& Minus2)
{
	const bool bPlus = PC.IsInputKeyDown(Plus) || PC.IsInputKeyDown(Plus2);
	const bool bMinus = PC.IsInputKeyDown(Minus) || PC.IsInputKeyDown(Minus2);
	return (bPlus ? 1.0 : 0.0) - (bMinus ? 1.0 : 0.0);
}

double PadAxis(const APlayerController& PC, const FKey& Key)
{
	const double V = PC.GetInputAnalogKeyState(Key);
	return FMath::Abs(V) < 0.15 ? 0.0 : V;
}

void SetCVar(const TCHAR* Name, int32 Value)
{
	if (IConsoleVariable* Var = IConsoleManager::Get().FindConsoleVariable(Name))
	{
		Var->Set(Value, ECVF_SetByCode);
	}
}

/** Graphics built into the processor have little or no memory of their own. */
bool NeedsLightGraphics()
{
	if (FParse::Param(FCommandLine::Get(), TEXT("TFLight")))
	{
		return true;
	}
	if (FParse::Param(FCommandLine::Get(), TEXT("TFFull")))
	{
		return false;
	}
	FTextureMemoryStats Stats;
	RHIGetTextureMemoryStats(Stats);
	return Stats.DedicatedVideoMemory >= 0 && Stats.DedicatedVideoMemory < 2500ll * 1024 * 1024;
}
} // namespace

ATFPlanePawn::ATFPlanePawn()
{
	PrimaryActorTick.bCanEverTick = true;
	USceneComponent* Root = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	SetRootComponent(Root);
	Camera = CreateDefaultSubobject<UCameraComponent>(TEXT("Camera"));
	Camera->SetupAttachment(Root);
	Camera->SetUsingAbsoluteLocation(true);
	Camera->SetUsingAbsoluteRotation(true);
	bUseControllerRotationYaw = false;
}

void ATFPlanePawn::BeginPlay()
{
	Super::BeginPlay();
	SetQuality(NeedsLightGraphics() ? 0 : 4);
	Data = GetGameInstance()->GetSubsystem<UTFData>();
	if (!Data || !Data->bReady)
	{
		Say(TEXT("Content/Data is missing or damaged: see the Output Log"));
		return;
	}
	Flight.World = &Data->Terrain;
	SelectPlane(Data->FindPlane("kestrel"));
}

void ATFPlanePawn::Say(const FString& Text)
{
	Message = Text;
	MessageTime = 3.0f;
}

void ATFPlanePawn::SetQuality(int32 Level)
{
	QualityLevel = Level;
	const bool bLight = Level == 0;
	Scalability::FQualityLevels Levels;
	Levels.SetFromSingleQualityLevel(FMath::Max(Level - 1, 0));
	if (bLight)
	{
		Levels.ResolutionQuality = 60.0f; // draw fewer pixels and scale the picture up
	}
	Scalability::SetQualityLevels(Levels);
	// Light drops the features that built-in graphics are too slow for.
	SetCVar(TEXT("r.DynamicGlobalIlluminationMethod"), bLight ? 0 : 1); // Lumen
	SetCVar(TEXT("r.ReflectionMethod"), bLight ? 0 : 1);
	SetCVar(TEXT("r.Shadow.Virtual.Enable"), bLight ? 0 : 1);
	SetCVar(TEXT("r.VolumetricCloud"), bLight ? 0 : 1);
	SetCVar(TEXT("r.AntiAliasingMethod"), bLight ? 2 : 4); // TAA is cheaper than TSR
}

void ATFPlanePawn::SelectPlane(int32 Index)
{
	const int32 Count = static_cast<int32>(Data->Planes.size());
	PlaneIndex = ((Index % Count) + Count) % Count;
	const Tf::PlaneSpec& Spec = Data->Planes[PlaneIndex];
	Flight.SetPlane(Spec);

	for (UProceduralMeshComponent* Mesh : PartMeshes)
	{
		Mesh->DestroyComponent();
	}
	PartMeshes.Reset();
	Pose = Tf::ModelPose();
	if (Data->LoadModel(FString::Printf(TEXT("models/%s.tfm"), UTF8_TO_TCHAR(Spec.Id.c_str())), Model))
	{
		TArray<UMaterialInterface*> Materials;
		for (const Tf::ModelMaterial& M : Model.Materials)
		{
			Materials.Add(Data->MakeMaterial(M));
		}
		Model.Evaluate(Pose, PartXforms);
		for (size_t I = 0; I < Model.Parts.size(); ++I)
		{
			UProceduralMeshComponent* Mesh = NewObject<UProceduralMeshComponent>(this);
			Mesh->SetupAttachment(GetRootComponent());
			Mesh->RegisterComponent();
			Mesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
			TfBuildSections(Mesh, Model.Parts[I], PartXforms[I], Materials);
			PartMeshes.Add(Mesh);
		}
	}
	SpawnRunway();
	Say(UTF8_TO_TCHAR(Spec.Name.c_str()));
}

void ATFPlanePawn::SpawnRunway()
{
	const Tf::Terrain& T = Data->Terrain;
	Flight.SpawnOnGround({0.0, T.FieldElevation, T.RunwayHalfLength - 45.0}, 0.0);
	AfterSpawn();
	Say(TEXT("Hold Shift for full throttle. Move the mouse up a little to take off"));
}

void ATFPlanePawn::SpawnAir()
{
	const double Speed = FMath::Max(FMath::Min(85.0, Flight.Spec->RefSpeed * 1.05), Flight.Spec->ApproachSpeed(Flight.Mass()) * 1.2);
	Flight.SpawnInAir({0.0, 450.0, 4000.0}, 0.0, Speed);
	AfterSpawn();
}

void ATFPlanePawn::AfterSpawn()
{
	Aim.Reset(Flight);
	StickPitch = StickRoll = StickYaw = 0.0;
	Current.b = Flight.Basis;
	Current.o = Flight.Pos;
	Previous = Drawn = Current;
	ViewForward = Flight.Forward();
	LookYaw = LookPitch = 0.0;
	Leftover = 0.0;
	bRefuelSaid = false;
}

FVector ATFPlanePawn::GetAimPoint() const { return TfPos(Drawn.o + Aim.Direction() * 2000.0); }
FVector ATFPlanePawn::GetNosePoint() const { return TfPos(Drawn.o - Drawn.b.z * 2000.0); }

// ---------------------------------------------------------------- controls

void ATFPlanePawn::ReadButtons(APlayerController& PC)
{
	const auto Pressed = [&PC](const FKey& Key) { return PC.WasInputKeyJustPressed(Key); };
	if (Pressed(EKeys::R))
	{
		SpawnRunway();
	}
	if (Pressed(EKeys::T))
	{
		SpawnAir();
	}
	if (Pressed(EKeys::M))
	{
		SelectPlane(PlaneIndex + (PC.IsInputKeyDown(EKeys::LeftAlt) ? -1 : 1));
	}
	if (Pressed(EKeys::C) || Pressed(EKeys::Gamepad_RightThumbstick))
	{
		View = View == ETFView::Chase ? ETFView::Cockpit : (View == ETFView::Cockpit ? ETFView::Orbit : ETFView::Chase);
		LookYaw = View == ETFView::Orbit ? 150.0 : 0.0;
		LookPitch = View == ETFView::Orbit ? 12.0 : 0.0;
	}
	if (Pressed(EKeys::X))
	{
		bMouseSteer = !bMouseSteer;
		Aim.Reset(Flight);
		Say(bMouseSteer ? TEXT("Mouse steering ON") : TEXT("Mouse steering OFF: fly with W A S D"));
	}
	if (Pressed(EKeys::H))
	{
		bShowHelp = !bShowHelp;
	}
	if (Pressed(EKeys::F4))
	{
		SetQuality((QualityLevel + 1) % 5);
		const TCHAR* Names[] = {TEXT("Light"), TEXT("Low"), TEXT("Medium"), TEXT("High"), TEXT("Epic")};
		Say(FString::Printf(TEXT("Graphics: %s"), Names[QualityLevel]));
	}
	if (Flight.bCrashed)
	{
		return;
	}
	if (Pressed(EKeys::G) || Pressed(EKeys::Gamepad_FaceButton_Top))
	{
		if (Flight.ToggleGear())
		{
			Say(Flight.bGearDown ? TEXT("Gear down") : TEXT("Gear up"));
		}
		else
		{
			Say(Flight.Spec->bGearRetractable ? TEXT("Gear locked: weight on wheels") : TEXT("This plane's gear is fixed"));
		}
	}
	const int32 FlapStep = (Pressed(EKeys::F) || Pressed(EKeys::Gamepad_DPad_Down) ? 1 : 0) - (Pressed(EKeys::V) || Pressed(EKeys::Gamepad_DPad_Up) ? 1 : 0);
	if (FlapStep != 0)
	{
		Flight.SetFlapNotch(Flight.FlapNotch + FlapStep);
		Say(FString::Printf(TEXT("Flaps %d deg"), FMath::RoundToInt(Flight.Spec->FlapNotches[Flight.FlapNotch] * Flight.Spec->FlapMaxDeg)));
	}
	if (Pressed(EKeys::O))
	{
		Flight.bCanopyOpen = !Flight.bCanopyOpen;
	}
	if (Pressed(EKeys::K) && Flight.Spec->bHasHook)
	{
		Flight.bHookDown = !Flight.bHookDown;
	}
}

void ATFPlanePawn::ReadStick(APlayerController& PC, float DeltaSeconds)
{
	// Mouse: steers, or looks around while the right button is held (always looks in the orbit view).
	double MouseX = 0.0, MouseY = 0.0;
	PC.GetInputMouseDelta(MouseX, MouseY);
	bLooking = PC.IsInputKeyDown(EKeys::RightMouseButton);
	if (bLooking || View == ETFView::Orbit)
	{
		LookYaw = Tf::WrapDeg(LookYaw + MouseX * 3.0);
		LookPitch = FMath::Clamp(LookPitch + MouseY * 3.0, -80.0, 85.0);
		SinceLook = 0.0;
	}
	else if (bMouseSteer)
	{
		Aim.Move(MouseX * MouseSteerSpeed, MouseY * MouseSteerSpeed);
	}
	if (PC.WasInputKeyJustPressed(EKeys::MouseScrollUp) || PC.WasInputKeyJustPressed(EKeys::MouseScrollDown))
	{
		const double Dir = PC.WasInputKeyJustPressed(EKeys::MouseScrollUp) ? -1.0 : 1.0;
		if (View == ETFView::Cockpit)
		{
			CockpitFov = FMath::Clamp(CockpitFov + Dir * 5.0, 30.0, 100.0);
		}
		else
		{
			Zoom = FMath::Clamp(Zoom * (1.0 + 0.12 * Dir), 0.5, 6.0);
		}
	}

	// Keyboard and gamepad stick. Keys are on or off, so the stick moves toward them.
	const double WantPitch = Tf::Clamp(KeyAxis(PC, EKeys::S, EKeys::Down, EKeys::W, EKeys::Up) - PadAxis(PC, EKeys::Gamepad_LeftY), -1.0, 1.0);
	const double WantRoll = Tf::Clamp(KeyAxis(PC, EKeys::D, EKeys::Right, EKeys::A, EKeys::Left) + PadAxis(PC, EKeys::Gamepad_LeftX), -1.0, 1.0);
	const double WantYaw = Tf::Clamp(KeyAxis(PC, EKeys::E, EKeys::E, EKeys::Q, EKeys::Q) + PadAxis(PC, EKeys::Gamepad_RightX), -1.0, 1.0);
	StickPitch = Tf::MoveToward(StickPitch, WantPitch, 3.5 * DeltaSeconds);
	StickRoll = Tf::MoveToward(StickRoll, WantRoll, 4.5 * DeltaSeconds);
	StickYaw = Tf::MoveToward(StickYaw, WantYaw, 3.5 * DeltaSeconds);

	const double Thr = KeyAxis(PC, EKeys::LeftShift, EKeys::Equals, EKeys::LeftControl, EKeys::Hyphen)
		+ PC.GetInputAnalogKeyState(EKeys::Gamepad_RightTriggerAxis) - PC.GetInputAnalogKeyState(EKeys::Gamepad_LeftTriggerAxis);
	Flight.Throttle = Tf::Clamp(Flight.Throttle + Thr * 0.45 * DeltaSeconds, 0.0, 1.0);
	const bool bBrakeKey = PC.IsInputKeyDown(EKeys::B) || PC.IsInputKeyDown(EKeys::Gamepad_FaceButton_Right);
	// Parked with the engine idling, the brakes hold by themselves.
	const bool bParked = Flight.bOnGround && Flight.Throttle < 0.05 && Flight.Velocity.Length() < 3.0;
	Flight.Brakes = bBrakeKey || bParked ? 1.0 : 0.0;
}

void ATFPlanePawn::StepPhysics(double Dt)
{
	Flight.Wind = Weather.Tick(Dt, Flight.Agl);
	const bool bHands = FMath::Abs(StickPitch) > 0.02 || FMath::Abs(StickRoll) > 0.02 || FMath::Abs(StickYaw) > 0.02;
	if (bMouseSteer && !bHands)
	{
		Aim.Fly(Flight, Dt);
	}
	else
	{
		// Keys and gamepad win over the mouse; the aim point waits at the nose.
		Flight.InPitch = StickPitch;
		Flight.InRoll = StickRoll;
		Flight.InYaw = StickYaw;
		Aim.Reset(Flight);
	}
	Flight.Tick(Dt);

	if (Flight.TouchdownSink >= 0.0)
	{
		if (Flight.Airspeed > 15.0)
		{
			const double Fpm = Flight.TouchdownSink * 196.85;
			const TCHAR* Verdict = Fpm < 200.0 ? TEXT("Butter!") : (Fpm < 450.0 ? TEXT("Good landing") : (Fpm < 700.0 ? TEXT("Firm landing") : TEXT("Hard landing!")));
			Say(FString::Printf(TEXT("Touchdown %.0f ft/min - %s%s"), Fpm, Verdict, Data->Terrain.OnRunway(Flight.Pos.x, Flight.Pos.z) ? TEXT("") : TEXT("  (off the runway)")));
		}
		Flight.TouchdownSink = -1.0;
	}
	// Refuel when stopped on the ground with the throttle closed.
	if (Flight.bOnGround && Flight.Velocity.Length() < 0.5 && Flight.Throttle < 0.05 && Flight.Fuel < Flight.Spec->FuelMax - 1.0)
	{
		Flight.Fuel += 15.0 * Dt;
		Flight.bEngineRunning = true;
		if (!bRefuelSaid)
		{
			Say(TEXT("Refuelling..."));
			bRefuelSaid = true;
		}
	}
}

void ATFPlanePawn::Tick(float DeltaSeconds)
{
	Super::Tick(DeltaSeconds);
	MessageTime -= DeltaSeconds;
	APlayerController* PC = Cast<APlayerController>(GetController());
	if (!Data || !Data->bReady || !Flight.Spec || !PC)
	{
		return;
	}
	ReadButtons(*PC);
	ReadStick(*PC, DeltaSeconds);

	// Physics always runs at 120 steps a second, whatever the frame rate.
	Leftover = FMath::Min(Leftover + DeltaSeconds, 0.1);
	while (Leftover >= PhysicsStep)
	{
		Leftover -= PhysicsStep;
		Previous = Current;
		StepPhysics(PhysicsStep);
		Current.b = Flight.Basis;
		Current.o = Flight.Pos;
	}
	const double T = Leftover / PhysicsStep;
	Drawn.o = Previous.o + (Current.o - Previous.o) * T;
	Tf::Mat3 Mix;
	Mix.x = Previous.b.x + (Current.b.x - Previous.b.x) * T;
	Mix.y = Previous.b.y + (Current.b.y - Previous.b.y) * T;
	Mix.z = Previous.b.z + (Current.b.z - Previous.b.z) * T;
	Drawn.b = Mix.Orthonormalized();
	SetActorTransform(TfTransform(Drawn));

	UpdateModel(DeltaSeconds);
	UpdateCamera(DeltaSeconds);
}

// ---------------------------------------------------------------- model

void ATFPlanePawn::UpdateModel(float DeltaSeconds)
{
	using Tf::Channel;
	Pose[Channel::Gear] = Flight.Gear;
	Pose[Channel::Flaps] = Flight.Flaps;
	Pose[Channel::Canopy] = Flight.Canopy;
	Pose[Channel::Hook] = Flight.Hook;
	Pose[Channel::Aileron] = Flight.Aileron;
	Pose[Channel::Elevator] = Flight.Elevator;
	Pose[Channel::Rudder] = Flight.Rudder;
	Pose[Channel::Steer] = Flight.bOnGround ? Flight.InYaw : 0.0;
	Pose[Channel::Throttle] = Flight.Throttle;
	// Swing wings spread for landing and sweep back with Mach.
	const double WantSweep = Flight.Gear > 0.5 ? 0.0 : Tf::SmoothStep(0.45, 0.95, Flight.Mach);
	Pose[Channel::Sweep] = Tf::MoveToward(Pose[Channel::Sweep], WantSweep, DeltaSeconds * 0.15);
	const Channel Comp[3] = {Channel::Comp0, Channel::Comp1, Channel::Comp2};
	for (size_t I = 0; I < 3 && I < Flight.WheelSpin.size(); ++I)
	{
		Pose[Comp[I]] = Flight.WheelCompression[I];
		Pose.WheelAngle[I] = Flight.WheelSpin[I];
	}
	// Shown slower than real above 9 turns a second, which would only flicker.
	const double Rev = Flight.Rpm / 60.0;
	const double Shown = FMath::Min(Rev, 9.0) + FMath::Max(Rev - 9.0, 0.0) * 0.07;
	Pose.PropAngle = FMath::Fmod(Pose.PropAngle + Shown * 2.0 * Tf::kPi * DeltaSeconds, 2.0 * Tf::kPi);
	Pose.Flame = Flight.Afterburner * FMath::FRandRange(0.9f, 1.1f);

	Model.Evaluate(Pose, PartXforms);
	for (int32 I = 0; I < PartMeshes.Num(); ++I)
	{
		const uint32 Flags = Model.Parts[I].Flags;
		PartMeshes[I]->SetRelativeTransform(TfTransform(PartXforms[I]));
		if (Flags & Tf::PartFlame)
		{
			PartMeshes[I]->SetVisibility(Flight.Afterburner > 0.02);
		}
		if (Flags & Tf::PartHead)
		{
			PartMeshes[I]->SetVisibility(View != ETFView::Cockpit);
		}
	}
}

// ---------------------------------------------------------------- camera

void ATFPlanePawn::UpdateCamera(float DeltaSeconds)
{
	const Tf::Vec3 WorldUp(0, 1, 0);
	if (!bLooking && View != ETFView::Orbit)
	{
		SinceLook += DeltaSeconds;
		if (SinceLook > 0.8)
		{
			const double Ease = 1.0 - FMath::Exp(-3.0 * DeltaSeconds);
			LookYaw = Tf::Lerp(LookYaw, 0.0, Ease);
			LookPitch = Tf::Lerp(LookPitch, 0.0, Ease);
		}
	}
	const Tf::Mat3 Look = Tf::Mat3::AxisAngle({0, 1, 0}, Tf::Rad(-LookYaw)) * Tf::Mat3::AxisAngle({1, 0, 0}, Tf::Rad(LookPitch));
	const double Size = FMath::Max(Flight.Spec->WingSpan, 9.0);
	Tf::Xform Cam;
	double Fov = 75.0;
	if (View == ETFView::Cockpit)
	{
		Cam.b = Drawn.b * Look * Tf::Mat3::AxisAngle({1, 0, 0}, Tf::Rad(-6.0));
		Cam.o = Drawn * Flight.Spec->PilotEye;
		Fov = CockpitFov;
	}
	else if (View == ETFView::Orbit)
	{
		Cam.b = Tf::Mat3::AxisAngle({0, 1, 0}, Tf::Rad(-LookYaw)) * Tf::Mat3::AxisAngle({1, 0, 0}, Tf::Rad(-LookPitch));
		Cam.o = Drawn.o + Cam.b.z * (Size * 1.7 * Zoom);
	}
	else
	{
		// Follow the aim point when the mouse steers, otherwise the nose.
		const Tf::Vec3 Want = bMouseSteer && !Flight.bCrashed ? Aim.Direction() : -Drawn.b.z;
		const double Ease = 1.0 - FMath::Exp(-(bMouseSteer ? 12.0 : 5.0) * DeltaSeconds);
		ViewForward = (ViewForward + (Want - ViewForward) * Ease).Normalized();
		if (FMath::Abs(ViewForward.y) > 0.985)
		{
			ViewForward = Tf::Vec3(ViewForward.x, ViewForward.y > 0 ? 0.985 : -0.985, ViewForward.z).Normalized();
		}
		const Tf::Mat3 Frame = LookAlong(ViewForward, WorldUp) * Look;
		Cam.b = Frame;
		Cam.o = Drawn.o + Frame.z * (Size * 1.35 * Zoom) + Frame.y * (Size * 0.28 * Zoom);
	}
	// Never under the ground or the sea.
	Cam.o.y = FMath::Max(Cam.o.y, Data->Terrain.SurfaceAt(Cam.o.x, Cam.o.z) + 0.8);
	const FTransform T = TfTransform(Cam);
	Camera->SetWorldLocationAndRotation(T.GetLocation(), T.GetRotation());
	Camera->SetFieldOfView(static_cast<float>(Fov));
}
