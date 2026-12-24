#pragma once
// Aircraft specs, read from Content/Data/planes.txt (exported from the Godot game).

#include "TfMath.h"

#include <map>
#include <string>
#include <vector>

namespace Tf
{
struct WheelSpec
{
	Vec3 Pos;
	double Radius = 0.3;
	bool bSteer = false, bBrake = false, bSkid = false;
};

struct PlaneSpec
{
	std::string Id, Name, Era, Country, Role, Description, EngineType;
	std::map<std::string, double> Num;
	std::vector<double> FlapNotches;
	std::vector<WheelSpec> Wheels;
	std::vector<Vec3> CrashPoints;

	// Copied out of Num once by Finish(), because the flight model reads them 240 times a second.
	double MassEmpty = 0, FuelMax = 0, FuelBurnFull = 0;
	Vec3 Inertia, PilotEye;
	double WingArea = 0, WingSpan = 0, Oswald = 0, Cl0 = 0, ClAlpha = 0, StallDeg = 0, StallNegDeg = 0;
	double Cd0 = 0, CdGear = 0, CdFlaps = 0, ClFlaps = 0, CdWave = 0, MachCrit = 0.85;
	double Power = 0, StaticThrust = 0, PropEfficiency = 0, IdlePower = 0, RpmIdle = 0, RpmMax = 1;
	double PropEtaLow = 0, PropVLow = 0, PropVHigh = 0, CritAlt = 0;
	double ThrustDry = 0, ThrustAb = 0, TsfcDry = 0, TsfcAb = 0, GLimit = 0, TvcPower = 0;
	double RefSpeed = 1, RollPower = 0, RollDamping = 0, PitchPower = 0, PitchStability = 0, PitchDamping = 0;
	double YawPower = 0, YawStability = 0, YawDamping = 0, DihedralEffect = 0, SideForce = 0, TorqueYaw = 0;
	double PropWash = 0, Gyro = 0;
	double SuspK = 0, SuspC = 0, SuspTravel = 0.2, MaxSteerDeg = 0, GearTime = 5, GroundPitchDeg = 0, AglOffset = 0;
	double ClMax = 0, FlapMaxDeg = 0, NeverExceed = 0;
	bool bJet = false, bGearRetractable = true, bHasCanopy = true, bHasHook = false;
	bool bHasEtaLow = false, bHasCritAlt = false;

	double Get(const char* Key, double Default = 0.0) const;
	void Finish();
	/** 1.3 x stall speed with full flaps at this mass, m/s. */
	double ApproachSpeed(double Mass) const;
};

/** Parses planes.txt. Returns the planes in file order (oldest era first). */
std::vector<PlaneSpec> ParsePlanes(const std::string& Text);
} // namespace Tf
