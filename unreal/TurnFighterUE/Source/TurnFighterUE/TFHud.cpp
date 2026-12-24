#include "TFHud.h"

#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "TFPlanePawn.h"

namespace
{
const FLinearColor Green(0.35f, 1.0f, 0.45f);
const FLinearColor Amber(1.0f, 0.65f, 0.1f);
const FLinearColor Red(1.0f, 0.2f, 0.12f);
const FLinearColor White(1.0f, 1.0f, 1.0f);
} // namespace

void ATFHud::Text(const FString& S, float X, float Y, float Scale, const FLinearColor& Color, bool bCentre)
{
	UFont* Font = GEngine->GetMediumFont();
	if (bCentre)
	{
		float W = 0.0f, H = 0.0f;
		GetTextSize(S, W, H, Font, Scale);
		X -= W * 0.5f;
	}
	DrawText(S, FLinearColor(0.0f, 0.0f, 0.0f, 0.7f), X + 1.5f, Y + 1.5f, Font, Scale);
	DrawText(S, Color, X, Y, Font, Scale);
}

void ATFHud::Circle(const FVector& Point, float Radius, const FLinearColor& Color)
{
	const FVector P = Project(Point);
	const float Px = static_cast<float>(P.X), Py = static_cast<float>(P.Y);
	if (P.Z <= 0.0)
	{
		return; // behind the camera
	}
	const int32 Sides = 24;
	for (int32 I = 0; I < Sides; ++I)
	{
		const float A = static_cast<float>(I) * UE_TWO_PI / Sides;
		const float B = static_cast<float>(I + 1) * UE_TWO_PI / Sides;
		DrawLine(Px + FMath::Cos(A) * Radius, Py + FMath::Sin(A) * Radius, Px + FMath::Cos(B) * Radius, Py + FMath::Sin(B) * Radius, Color, 2.0f);
	}
}

void ATFHud::Horizon(const ATFPlanePawn& Plane)
{
	// A short level line on the true horizon, ahead of the nose.
	const Tf::Flight& F = Plane.GetFlight();
	const double H = FMath::DegreesToRadians(F.Heading);
	FVector Eye;
	FRotator Unused;
	GetOwningPlayerController()->GetPlayerViewPoint(Eye, Unused);
	const FVector Ahead(FMath::Cos(H), FMath::Sin(H), 0.0);
	const FVector Side(-FMath::Sin(H), FMath::Cos(H), 0.0);
	const FVector A = Project(Eye + (Ahead - Side * 0.12) * 1000000.0);
	const FVector B = Project(Eye + (Ahead + Side * 0.12) * 1000000.0);
	if (A.Z > 0.0 && B.Z > 0.0)
	{
		DrawLine(static_cast<float>(A.X), static_cast<float>(A.Y), static_cast<float>(B.X), static_cast<float>(B.Y), FLinearColor(0.35f, 1.0f, 0.45f, 0.6f), 1.5f);
	}
}

void ATFHud::DrawHUD()
{
	Super::DrawHUD();
	const ATFPlanePawn* Plane = Cast<ATFPlanePawn>(GetOwningPawn());
	if (!Canvas || !Plane)
	{
		return;
	}
	const float W = Canvas->ClipX;
	const float H = Canvas->ClipY;
	const float S = FMath::Max(H / 900.0f, 0.6f);
	const FString Message = Plane->GetMessage();
	if (!Message.IsEmpty())
	{
		Text(Message, W * 0.5f, H * 0.2f, 1.8f * S, White, true);
	}
	if (!Plane->GetSpec())
	{
		return;
	}
	const Tf::Flight& F = Plane->GetFlight();
	const Tf::PlaneSpec& Spec = *Plane->GetSpec();

	const float Delta = GetWorld()->GetDeltaSeconds();
	SmoothFps = FMath::Lerp(SmoothFps, 1.0f / FMath::Max(Delta, 0.0001f), 0.05f);
	Text(FString::Printf(TEXT("%.0f FPS"), SmoothFps), 10.0f * S, 8.0f * S, 1.1f * S, White);

	if (F.bCrashed)
	{
		Text(UTF8_TO_TCHAR(F.CrashReason.c_str()), W * 0.5f, H * 0.4f, 2.4f * S, Red, true);
		Text(TEXT("R: back to the runway     T: start in the air"), W * 0.5f, H * 0.4f + 50.0f * S, 1.5f * S, White, true);
		return;
	}

	Horizon(*Plane);
	Circle(Plane->GetNosePoint(), 7.0f * S, Green);
	if (Plane->IsMouseSteering())
	{
		Circle(Plane->GetAimPoint(), 20.0f * S, White);
	}

	const float Row = 26.0f * S;
	float Y = H - 9.0f * Row;
	const float Left = 24.0f * S;
	const auto Line = [&](const FString& T, const FLinearColor& C)
	{
		Text(T, Left, Y, 1.35f * S, C);
		Y += Row;
	};
	const bool bFast = F.Ias > Spec.NeverExceed;
	Line(FString::Printf(TEXT("SPEED  %.0f kt   MACH %.2f"), F.Ias * 1.94384, F.Mach), bFast ? Red : Green);
	Line(FString::Printf(TEXT("ALT    %.0f ft   (%.0f above ground)"), F.Pos.y * 3.28084, FMath::Max(F.Agl, 0.0) * 3.28084), Green);
	Line(FString::Printf(TEXT("CLIMB  %+.0f ft/min"), F.Velocity.y * 196.85), Green);
	Line(FString::Printf(TEXT("HDG    %03.0f   G %.1f"), F.Heading, F.GLoad), Green);
	Line(FString::Printf(TEXT("THR    %.0f %%%s"), F.Throttle * 100.0, F.Afterburner > 0.1 ? TEXT("  AFTERBURNER") : TEXT("")), F.Afterburner > 0.1 ? Amber : Green);
	Line(FString::Printf(TEXT("FUEL   %.0f kg"), F.Fuel), F.Fuel < Spec.FuelMax * 0.1 ? Red : Green);
	Line(FString::Printf(TEXT("FLAPS  %.0f deg   GEAR %s%s"), F.Flaps * Spec.FlapMaxDeg, F.Gear > 0.98 ? TEXT("DOWN") : (F.Gear < 0.02 ? TEXT("UP") : TEXT("MOVING")), F.Brakes > 0.5 ? TEXT("   BRAKES") : TEXT("")), Green);

	if (F.bStallWarning)
	{
		Text(TEXT("STALL"), W * 0.5f, H * 0.3f, 2.4f * S, Red, true);
	}
	if (Plane->ShowHelp())
	{
		const TCHAR* Help[] = {
			TEXT("Mouse: point where you want to fly"),
			TEXT("Shift / Ctrl: throttle"),
			TEXT("W A S D, Q E: fly by hand"),
			TEXT("Right mouse: look around    Wheel: zoom"),
			TEXT("G gear    F / V flaps    B brakes"),
			TEXT("C camera    M next plane    X mouse steering"),
			TEXT("R runway    T in the air    O canopy"),
			TEXT("F4 graphics quality    H hide this"),
		};
		float Hy = 10.0f * S;
		for (const TCHAR* L : Help)
		{
			Text(L, W - 400.0f * S, Hy, 1.1f * S, FLinearColor(1.0f, 1.0f, 1.0f, 0.85f));
			Hy += 21.0f * S;
		}
	}
}
