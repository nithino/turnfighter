#include "TfMouseAim.h"

namespace Tf
{
void MouseAim::Reset(const Flight& F)
{
	AimHeading = F.Heading;
	AimPitch = F.bOnGround ? 0.0 : F.PitchDeg;
	PitchHold = 0.0;
}

void MouseAim::Move(double Right, double Up)
{
	AimHeading = std::fmod(AimHeading + Right + 720.0, 360.0);
	AimPitch = Clamp(AimPitch + Up, -80.0, 80.0);
}

Vec3 MouseAim::Direction() const
{
	const double H = Rad(AimHeading), P = Rad(AimPitch);
	return {std::sin(H) * std::cos(P), std::sin(P), -std::cos(H) * std::cos(P)};
}

void MouseAim::Fly(Flight& F, double Dt)
{
	const PlaneSpec& S = *F.Spec;
	const double HeadErr = WrapDeg(AimHeading - F.Heading);
	const double StallSpeed = F.Spec->ApproachSpeed(F.Mass()) / 1.3;

	if (F.bOnGround)
	{
		// Steer with the wheels, keep the wings level, lift the nose once fast enough.
		F.InYaw = Clamp(HeadErr * 0.12 + Deg(F.Omega.y) * 0.03, -1.0, 1.0);
		F.InRoll = Clamp(-F.BankDeg * 0.05, -1.0, 1.0);
		const double Want = Clamp(AimPitch, 0.0, 10.0);
		const bool bRotate = F.Ias > StallSpeed * 1.15 && AimPitch > 2.0;
		F.InPitch = bRotate ? Clamp((Want - F.PitchDeg) * 0.1, 0.0, 1.0) : 0.0;
		PitchHold = 0.0;
		return;
	}

	const double V = std::max(F.Airspeed, 15.0);
	// Turn: pick the bank angle that gives the wanted turn rate, then roll to it.
	const double TurnRate = Rad(HeadErr) * 0.9; // rad/s
	// The steepest bank is what 70 % of the lift available at this speed can hold level.
	const double ClMax = S.Cl0 + S.ClAlpha * Rad(S.StallDeg);
	const double LiftG = 0.5 * 1.225 * F.Ias * F.Ias * S.WingArea * ClMax / (F.Mass() * 9.81);
	const double TurnG = Clamp(LiftG * 0.7, 1.06, S.GLimit > 0.0 ? std::min(S.GLimit * 0.8, 5.5) : 4.0);
	const double MaxBank = Deg(std::acos(1.0 / TurnG));
	const double WantBank = Clamp(Deg(std::atan(V * TurnRate / 9.81)), -MaxBank, MaxBank);
	const double RollRate = -F.Omega.z;
	const double RollAuth = std::max(S.RollPower / std::max(S.RollDamping, 0.1), 0.3); // rad/s at full stick
	const double WantRoll = Clamp(Rad(WrapDeg(WantBank - F.BankDeg)) * 2.5, -RollAuth, RollAuth);
	F.InRoll = Clamp((WantRoll + (WantRoll - RollRate) * 0.4) / (RollAuth * Clamp(V / S.RefSpeed, 0.35, 1.5)), -1.0, 1.0);

	// Pitch: follow the aim point, but do not climb steeper than the speed allows.
	const double MaxClimb = Lerp(2.0, 80.0, Clamp((F.Ias / StallSpeed - 1.15) / 0.6, 0.0, 1.0));
	const double PitchErr = Rad(std::min(AimPitch, MaxClimb) - F.PitchDeg);
	const double Bank = Rad(Clamp(F.BankDeg, -80.0, 80.0));
	const double LevelTurn = 9.81 / V * std::sin(Bank) * std::tan(Bank); // pitch rate of a level turn
	const double WantRate = Clamp(PitchErr * 1.5, -0.5, 0.7) * std::max(std::cos(Bank), 0.3) + LevelTurn;
	const double RateErr = WantRate - F.Omega.x;
	const double Qn = Clamp(0.5 * AirDensity(F.Pos.y) * V * V / (0.5 * 1.225 * S.RefSpeed * S.RefSpeed), 0.08, 2.0);
	const double Gain = 1.0 / (S.PitchPower * Qn);
	PitchHold = Clamp(PitchHold + RateErr * 6.0 * Gain * S.PitchDamping * Dt, -1.0, 1.0);
	double Stick = PitchHold + RateErr * 4.0 * Gain;
	// Ease off before the wing stalls.
	const double StallAlpha = S.StallDeg - 3.0 * F.Flaps;
	const double Room = StallAlpha - 3.0 - Deg(F.Aoa);
	const double AlphaStick = S.PitchStability * F.Aoa / S.PitchPower; // stick that holds this angle
	const double Limit = Clamp(AlphaStick + Room * 0.08, -1.0, 1.0);
	if (Stick > Limit)
	{
		Stick = Limit;
		PitchHold = std::min(PitchHold, Limit);
	}
	F.InPitch = Clamp(Stick, -1.0, 1.0);
	F.InYaw = 0.0; // auto-rudder keeps the turn coordinated
}
} // namespace Tf
