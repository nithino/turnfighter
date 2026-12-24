#include "TfFlight.h"

namespace Tf
{
namespace
{
constexpr double kG = 9.81;

double WaveDrag(const PlaneSpec& S, double M)
{
	if (S.CdWave <= 0.0 || M <= S.MachCrit)
	{
		return 0.0;
	}
	return M < 1.05 ? S.CdWave * SmoothStep(S.MachCrit, 1.05, M) : S.CdWave * std::pow(1.05 / M, 0.8);
}
} // namespace

double AirDensity(double H) { return 1.225 * std::exp(-std::max(H, 0.0) / 8500.0); }
double SpeedOfSound(double H) { return 20.05 * std::sqrt(std::max(288.15 - 0.0065 * std::max(H, 0.0), 216.65)); }

void Flight::SetPlane(const PlaneSpec& S)
{
	Spec = &S;
	Fuel = S.FuelMax;
	WheelCompression.assign(S.Wheels.size(), 0.0);
	WheelSpin.assign(S.Wheels.size(), 0.0);
}

void Flight::ResetCommon()
{
	bCrashed = false;
	CrashReason.clear();
	Omega = Vec3();
	Fuel = Spec->FuelMax;
	bEngineRunning = true;
	Canopy = Hook = 0.0;
	bCanopyOpen = bHookDown = false;
	Trim = InPitch = InRoll = InYaw = 0.0;
	EnginePower = Afterburner = 0.0;
	Rpm = Spec->RpmIdle;
	TouchdownSink = -1.0;
	AirTime = 0.0;
	GLoad = 1.0;
	bStalled = bStallWarning = false;
	std::fill(WheelCompression.begin(), WheelCompression.end(), 0.0);
}

void Flight::SpawnOnGround(const Vec3& P, double HeadingDeg)
{
	ResetCommon();
	// The first main wheel (a tricycle's nose wheel is listed first and is steerable).
	const WheelSpec& W = Spec->Wheels[0].bSteer ? Spec->Wheels[1] : Spec->Wheels[0];
	const double Clear = -(W.Pos.y - W.Radius);
	const double Pitch = Rad(Spec->GroundPitchDeg);
	Basis = Mat3::AxisAngle({0, 1, 0}, Rad(-HeadingDeg)) * Mat3::AxisAngle({1, 0, 0}, Pitch);
	Pos = P + Vec3(0, Clear * std::cos(Pitch) + W.Pos.z * std::sin(Pitch) - 0.05, 0);
	Velocity = LastVelocity = Vec3();
	Gear = 1.0;
	bGearDown = true;
	FlapNotch = std::min(1, static_cast<int>(Spec->FlapNotches.size()) - 1);
	Flaps = Spec->FlapNotches[FlapNotch];
	Throttle = 0.0;
	Brakes = 1.0;
	bOnGround = true;
	UpdateReadouts(1.0 / 120.0);
	GLoad = 1.0;
}

void Flight::SpawnInAir(const Vec3& P, double HeadingDeg, double Speed)
{
	ResetCommon();
	Basis = Mat3::AxisAngle({0, 1, 0}, Rad(-HeadingDeg));
	Pos = P;
	Velocity = LastVelocity = Forward() * Speed;
	Gear = Spec->bGearRetractable ? 0.0 : 1.0;
	bGearDown = !Spec->bGearRetractable;
	FlapNotch = 0;
	Flaps = 0.0;
	Throttle = EnginePower = 0.7;
	Brakes = 0.0;
	bOnGround = false;
	UpdateReadouts(1.0 / 120.0);
	GLoad = 1.0;
}

bool Flight::ToggleGear()
{
	if (!Spec->bGearRetractable || (bGearDown && bOnGround))
	{
		return false;
	}
	bGearDown = !bGearDown;
	return true;
}

void Flight::SetFlapNotch(int N)
{
	FlapNotch = std::max(0, std::min(N, static_cast<int>(Spec->FlapNotches.size()) - 1));
}

void Flight::UpdateSystems(double Dt)
{
	const PlaneSpec& S = *Spec;
	SetFlapNotch(FlapNotch);
	Flaps = MoveToward(Flaps, S.FlapNotches[FlapNotch], Dt / 4.0);
	Gear = MoveToward(Gear, bGearDown ? 1.0 : 0.0, Dt / S.GearTime);
	Canopy = MoveToward(Canopy, bCanopyOpen && S.bHasCanopy ? 1.0 : 0.0, Dt / 2.5);
	Hook = MoveToward(Hook, bHookDown && S.bHasHook ? 1.0 : 0.0, Dt / 1.5);

	if (Fuel <= 0.0)
	{
		Fuel = 0.0;
		bEngineRunning = false;
	}
	const double Target = bEngineRunning ? S.IdlePower + (1.0 - S.IdlePower) * Throttle : 0.0;
	EnginePower = MoveToward(EnginePower, Target, Dt * (S.bJet ? 0.35 : 0.8));
	const bool bWantAb = S.bJet && S.ThrustAb > S.ThrustDry && bEngineRunning && Throttle > 0.97 && EnginePower > 0.95;
	Afterburner = MoveToward(Afterburner, bWantAb ? 1.0 : 0.0, Dt / (bWantAb ? 1.2 : 0.4));
	const double RpmTarget = bEngineRunning
		? Lerp(S.RpmIdle, S.RpmMax, Clamp((EnginePower - S.IdlePower) / (1.0 - S.IdlePower), 0.0, 1.0))
		: Airspeed * 8.0; // windmilling
	Rpm = MoveToward(Rpm, RpmTarget, Dt * 1500.0);
	Fuel -= (S.bJet ? FuelFlow : S.FuelBurnFull * EnginePower) * Dt;
}

void Flight::Tick(double Dt)
{
	if (bCrashed || !Spec)
	{
		return;
	}
	UpdateSystems(Dt);
	// Two sub-steps keep the stiff landing-gear springs stable.
	for (int I = 0; I < 2; ++I)
	{
		Step(Dt * 0.5);
		if (bCrashed)
		{
			return;
		}
	}
	UpdateReadouts(Dt);
}

void Flight::Step(double Dt)
{
	const PlaneSpec& S = *Spec;
	const double M = Mass();
	const Vec3 Air = Velocity - Wind; // velocity through the air
	const double V = Air.Length();
	const Vec3 Vb = Basis.Transposed() * Air;
	const double Rho = AirDensity(Pos.y);
	const double Q = 0.5 * Rho * V * V;
	const double Qn = Q / (0.5 * 1.225 * S.RefSpeed * S.RefSpeed);
	const double Vn = V / S.RefSpeed;

	double Alpha = 0.0, Beta = 0.0;
	if (V > 1.0)
	{
		Alpha = std::atan2(-Vb.y, -Vb.z);
		Beta = std::atan2(Vb.x, -Vb.z);
		if (Vb.z > 0.0)
		{
			Alpha = Clamp(Alpha, -kPi / 2, kPi / 2);
		}
	}
	Aoa = Alpha;
	Slip = Beta;

	// Lift coefficient with stall
	const double Stall = Rad(S.StallDeg - 3.0 * Flaps);
	const double StallNeg = Rad(S.StallNegDeg);
	const double ClLin = S.Cl0 + S.ClAlpha * Clamp(Alpha, StallNeg, Stall) + S.ClFlaps * Flaps;
	const double Over = Alpha > Stall ? Alpha - Stall : (Alpha < StallNeg ? StallNeg - Alpha : 0.0);
	const double StallBlend = SmoothStep(0.0, Rad(5.0), Over);
	const double ClPost = 1.15 * std::sin(2.0 * Alpha) + S.ClFlaps * Flaps * 0.5;
	const double Cl = Lerp(ClLin, ClPost, StallBlend);
	bStalled = StallBlend > 0.5;
	bStallWarning = Alpha > Stall - Rad(3.0) && V > 5.0 && !bOnGround;

	// Drag coefficient, with less induced drag close to the ground
	const double Ar = S.WingSpan * S.WingSpan / S.WingArea;
	const double K = 1.0 / (kPi * Ar * S.Oswald) * Lerp(0.55, 1.0, Clamp(Agl / S.WingSpan, 0.0, 1.0));
	Mach = V / SpeedOfSound(Pos.y);
	const double SinA = std::sin(Alpha);
	const double Cd = S.Cd0 + WaveDrag(S, Mach) + S.CdGear * Gear + S.CdFlaps * Flaps + K * Cl * Cl + 1.1 * SinA * SinA + Canopy * 0.01;

	Vec3 Force(0.0, -M * kG, 0.0);
	if (V > 0.5)
	{
		const Vec3 Dir = Air / V;
		Force += Basis.x.Cross(Dir).Normalized() * (Q * S.WingArea * Cl);
		Force += Dir * (-Q * S.WingArea * Cd);
		Force += Basis.x * (Q * S.WingArea * -S.SideForce * Beta * 0.5);
	}

	// Thrust
	double Thrust = 0.0;
	FuelFlow = 0.0;
	if (bEngineRunning && S.bJet)
	{
		const double Lapse = std::pow(Rho / 1.225, 0.75);
		const double Dry = S.ThrustDry * EnginePower * Lapse * (1.0 + 0.15 * Mach);
		const double Reheat = (S.ThrustAb - S.ThrustDry) * Afterburner * Lapse * (1.0 + 1.5 * Mach);
		Thrust = Dry + Reheat;
		FuelFlow = Dry * S.TsfcDry + Reheat * S.TsfcAb;
	}
	else if (bEngineRunning)
	{
		const double PowerLapse = S.bHasCritAlt ? std::min(1.0, Rho / AirDensity(S.CritAlt)) : Rho / 1.225;
		double Eta = S.PropEfficiency;
		if (S.bHasEtaLow)
		{
			Eta = Lerp(S.PropEtaLow, Eta, Clamp((V - S.PropVLow) / (S.PropVHigh - S.PropVLow), 0.0, 1.0));
		}
		Thrust = std::min(S.StaticThrust * EnginePower, Eta * S.Power * EnginePower * PowerLapse / std::max(V, 1.0));
	}
	Force += Forward() * Thrust;

	// Rotation (accelerations in rad/s^2)
	const double RollRate = -Omega.z, PitchRate = Omega.x, YawRate = -Omega.y;
	Aileron = Clamp(InRoll, -1.0, 1.0);
	Elevator = Clamp(InPitch + Trim * 0.35, -1.0, 1.0);
	if (S.GLimit > 0.0 && Q > 1.0 && !bOnGround)
	{
		const double AlphaG = (S.GLimit * M * kG / (Q * S.WingArea) - S.Cl0) / S.ClAlpha;
		const double EMax = std::max(AlphaG * S.PitchStability / S.PitchPower, 0.15);
		Elevator = Clamp(Elevator, -EMax * 0.5, EMax);
	}
	Rudder = Clamp(InYaw, -1.0, 1.0);
	if (bAutoRudder && !bOnGround)
	{
		Rudder = Clamp(Rudder + Beta * 6.0 + Aileron * 0.15, -1.0, 1.0);
	}

	const double QnTail = bEngineRunning ? std::max(Qn, EnginePower * S.PropWash) : Qn;
	double PDot = S.RollPower * Aileron * Qn - S.RollDamping * Vn * RollRate - S.DihedralEffect * Beta * Qn;
	double QDot = S.PitchPower * Elevator * QnTail - S.PitchStability * Alpha * Qn - S.PitchDamping * Vn * PitchRate - 0.35 * Flaps * Qn;
	if (S.TvcPower > 0.0 && !bOnGround)
	{
		QDot += S.TvcPower * Clamp(InPitch, -1.0, 1.0) * Thrust / (M * kG) * Clamp(1.0 - Qn, 0.0, 1.0);
	}
	double RDot = S.YawPower * Rudder * QnTail + S.YawStability * Beta * Qn - S.YawDamping * Vn * YawRate;
	if (bEngineRunning)
	{
		RDot -= S.TorqueYaw * EnginePower * Clamp(1.0 - V / 60.0, 0.0, 1.0);
	}
	if (S.Gyro > 0.0)
	{
		const double Spin = S.Gyro * Rpm / S.RpmMax;
		QDot -= Spin * YawRate;
		RDot += Spin * PitchRate;
	}
	if (StallBlend > 0.0)
	{
		const double Noise = std::uniform_real_distribution<double>(-0.6, 0.6)(Rng);
		PDot *= 1.0 - 0.6 * StallBlend;
		PDot += StallBlend * (YawRate * 3.0 + Beta * 6.0 + Noise) * Clamp(Qn * 4.0, 0.2, 1.5);
	}
	Vec3 AngAcc(QDot, -RDot, -PDot);

	// Landing gear
	Vec3 Torque;
	bOnGround = false;
	if (Gear > 0.98 && World)
	{
		for (size_t I = 0; I < S.Wheels.size(); ++I)
		{
			Vec3 F, Contact;
			if (WheelForce(I, Dt, F, Contact))
			{
				Force += F;
				Torque += (Contact - Pos).Cross(F);
			}
			if (bCrashed)
			{
				return;
			}
		}
	}
	else
	{
		std::fill(WheelCompression.begin(), WheelCompression.end(), 0.0);
	}

	// Integrate
	Velocity += Force / M * Dt;
	const Vec3 Tb = Basis.Transposed() * Torque;
	AngAcc += Vec3(Tb.x / S.Inertia.x, Tb.y / S.Inertia.y, Tb.z / S.Inertia.z);
	Omega += AngAcc * Dt;
	const double OmegaLen = Omega.Length();
	if (OmegaLen > 6.0)
	{
		Omega = Omega * (6.0 / OmegaLen);
	}
	Pos += Velocity * Dt;
	const double Ang = Omega.Length() * Dt;
	if (Ang > 0.0)
	{
		Basis = (Basis * Mat3::AxisAngle(Omega.Normalized(), Ang)).Orthonormalized();
	}
	if (bOnGround)
	{
		if (AirTime > 1.0)
		{
			TouchdownSink = -Velocity.y;
		}
		AirTime = 0.0;
	}
	else
	{
		AirTime += Dt;
	}
	CheckCrash();
}

bool Flight::WheelForce(size_t I, double Dt, Vec3& Force, Vec3& Contact)
{
	const PlaneSpec& S = *Spec;
	const WheelSpec& W = S.Wheels[I];
	const Vec3 Centre = Pos + Basis * W.Pos;
	const double Ground = World->SurfaceAt(Centre.x, Centre.z);
	const double Pen = Ground - (Centre.y - W.Radius);
	if (Pen <= 0.0)
	{
		WheelCompression[I] = 0.0;
		return false;
	}
	bOnGround = true;
	Contact = Vec3(Centre.x, Ground, Centre.z);
	const Vec3 Pv = Velocity + Basis * Omega.Cross(Basis.Transposed() * (Contact - Pos));
	if (Pen > S.SuspTravel + 0.12)
	{
		Crash("Landing gear collapsed");
		return false;
	}
	WheelCompression[I] = Clamp(Pen / S.SuspTravel, 0.0, 1.0);
	double N = std::max(S.SuspK * Pen - S.SuspC * Pv.y, 0.0);
	if (Pen > S.SuspTravel)
	{
		N += S.SuspK * 8.0 * (Pen - S.SuspTravel);
	}

	Vec3 Fwd = Forward();
	if (W.bSteer)
	{
		const double Steer = Rad(S.MaxSteerDeg) * Clamp(1.0 - Velocity.Length() / 40.0, 0.15, 1.0);
		const double Dir = W.Pos.z > 0.0 ? -1.0 : 1.0; // a tail wheel steers the other way
		Fwd = Mat3::AxisAngle(Basis.y, -InYaw * Steer * Dir) * Fwd;
	}
	Fwd = Vec3(Fwd.x, 0.0, Fwd.z).Normalized();
	const Vec3 Lat = Vec3(0, 1, 0).Cross(Fwd).Normalized();
	const double VLong = Pv.Dot(Fwd), VLat = Pv.Dot(Lat);
	WheelSpin[I] = std::fmod(WheelSpin[I] + VLong / W.Radius * Dt, 2.0 * kPi);

	const double MuLat = W.bSkid ? 0.6 : 0.9;
	const double FLat = Clamp(-VLat * N * 2.5, -MuLat * N, MuLat * N);
	const double Roll = (W.bSkid ? 0.3 : 0.02) + (W.bBrake ? Brakes * 0.75 : 0.0);
	const double FLong = -Clamp(VLong * 4.0, -1.0, 1.0) * Roll * N;
	Force = Vec3(0, N, 0) + Lat * FLat + Fwd * FLong;
	return true;
}

void Flight::CheckCrash()
{
	if (!World)
	{
		return;
	}
	for (const Vec3& P : Spec->CrashPoints)
	{
		const Vec3 Wp = Pos + Basis * P;
		const double H = World->HeightAt(Wp.x, Wp.z);
		if (Wp.y < std::max(H, 0.0))
		{
			if (H < 0.0)
			{
				Crash("Ditched in the water");
			}
			else if (Gear < 0.98 && Velocity.Length() < 40.0 && Basis.y.y > 0.9)
			{
				Crash("Belly landing: the gear was up");
			}
			else
			{
				Crash("Crashed into the ground");
			}
			return;
		}
	}
	if (Pos.y < 0.5 && World->SurfaceAt(Pos.x, Pos.z) <= 0.01)
	{
		Crash("Ditched in the water");
	}
}

void Flight::Crash(const char* Reason)
{
	if (bCrashed)
	{
		return;
	}
	bCrashed = true;
	CrashReason = Reason;
	Velocity = Omega = Vec3();
}

void Flight::UpdateReadouts(double Dt)
{
	Airspeed = (Velocity - Wind).Length();
	Ias = Airspeed * std::sqrt(AirDensity(Pos.y) / 1.225);
	Agl = Pos.y - (World ? World->SurfaceAt(Pos.x, Pos.z) : 0.0) - Spec->AglOffset;
	const Vec3 F = Forward();
	Heading = Deg(std::atan2(F.x, -F.z));
	Heading = Heading < 0.0 ? Heading + 360.0 : Heading;
	PitchDeg = Deg(std::asin(Clamp(F.y, -1.0, 1.0)));
	BankDeg = Deg(std::atan2(-Basis.x.y, Basis.y.y));
	const Vec3 Accel = (Velocity - LastVelocity) / std::max(Dt, 0.0001);
	LastVelocity = Velocity;
	GLoad = Lerp(GLoad, (Accel + Vec3(0, kG, 0)).Dot(Basis.y) / kG, 0.2);
}

Vec3 Weather::Tick(double Dt, double Agl)
{
	// First-order gusts (about 2 s long). Calm at the surface, strongest above 150 m.
	const double Height = Clamp(Agl / 150.0, 0.15, 1.0);
	const double Sigma = 0.12 * Steady.Length() * Turbulence;
	const double Decay = std::exp(-Dt / 2.0);
	const double Kick = Sigma * std::sqrt(1.0 - Decay * Decay);
	Gust = Gust * Decay + Vec3(Normal(Rng), Normal(Rng) * 0.6, Normal(Rng)) * Kick;
	return Steady * Lerp(0.6, 1.0, Height) + Gust * Height;
}
} // namespace Tf
