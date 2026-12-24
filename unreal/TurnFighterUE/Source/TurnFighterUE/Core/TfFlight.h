#pragma once
// Flight model: a C++ port of scripts/aircraft.gd. unreal/tests replays flights
// recorded from the Godot version and checks that this one flies the same path.
// Not ported yet: carrier decks, the arresting hook's force, bombs and rockets.

#include "TfSpec.h"
#include "TfTerrain.h"

#include <random>

namespace Tf
{
double AirDensity(double H);
double SpeedOfSound(double H);

class Flight
{
public:
	const PlaneSpec* Spec = nullptr;
	const Terrain* World = nullptr;

	// Controls, -1..1 unless noted. Positive: nose up, roll right, nose right.
	double InPitch = 0, InRoll = 0, InYaw = 0;
	double Throttle = 0; // 0..1
	double Brakes = 0;   // 0..1
	double Trim = 0;
	int FlapNotch = 0;
	bool bGearDown = true, bCanopyOpen = false, bHookDown = false;
	bool bAutoRudder = true;

	/** Moving air, m/s. Zero in the Godot version. */
	Vec3 Wind;

	// Systems
	double Flaps = 0, Gear = 1, Canopy = 0, Hook = 0, EnginePower = 0, Rpm = 0, Fuel = 0, Afterburner = 0;
	bool bEngineRunning = true;

	// State
	Vec3 Pos, Velocity, Omega; // Omega is in body axes, rad/s
	Mat3 Basis;
	bool bCrashed = false, bOnGround = false;
	std::string CrashReason;
	std::vector<double> WheelCompression, WheelSpin;
	/** Sink rate of the last touchdown, m/s; set once per landing, reader resets it to -1. */
	double TouchdownSink = -1.0;

	// Readouts
	double Airspeed = 0, Ias = 0, Agl = 0, Aoa = 0, Slip = 0, GLoad = 1, Mach = 0;
	double Heading = 0, PitchDeg = 0, BankDeg = 0;
	bool bStallWarning = false, bStalled = false;

	// Control surface positions for the 3D model.
	double Aileron = 0, Elevator = 0, Rudder = 0;

	void SetPlane(const PlaneSpec& S);
	void SpawnOnGround(const Vec3& P, double HeadingDeg);
	void SpawnInAir(const Vec3& P, double HeadingDeg, double Speed);
	/** False when the lever is locked (fixed gear, or weight on the wheels). */
	bool ToggleGear();
	void SetFlapNotch(int N);
	/** Advance by Dt seconds. Call at a fixed 120 Hz. */
	void Tick(double Dt);
	double Mass() const { return Spec->MassEmpty + Fuel; }
	Vec3 Forward() const { return -Basis.z; }

private:
	void ResetCommon();
	void UpdateSystems(double Dt);
	void Step(double Dt);
	bool WheelForce(size_t I, double Dt, Vec3& Force, Vec3& Contact);
	void CheckCrash();
	void Crash(const char* Reason);
	void UpdateReadouts(double Dt);

	double FuelFlow = 0, AirTime = 0;
	Vec3 LastVelocity;
	std::mt19937 Rng{1234};
};

/** Light wind with gusts that grow with height and speed of the wind. */
class Weather
{
public:
	Vec3 Steady{0.0, 0.0, 4.0}; // from the north, down runway 36
	double Turbulence = 1.0;    // 0 = smooth air
	Vec3 Tick(double Dt, double Agl);

private:
	Vec3 Gust;
	std::mt19937 Rng{99};
	std::normal_distribution<double> Normal{0.0, 1.0};
};
} // namespace Tf
