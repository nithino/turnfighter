// Tests the engine-free part of the Unreal version against data recorded from
// the Godot game. Build and run: unreal/tests/run.sh
#include "TfFlight.h"
#include "TfModel.h"
#include "TfMouseAim.h"

#include <cstdio>
#include <fstream>
#include <iterator>
#include <sstream>

using namespace Tf;
static int Fails = 0;
static void Check(bool bOk, const std::string& What)
{
	std::printf("%s %s\n", bOk ? "ok  " : "FAIL", What.c_str());
	Fails += bOk ? 0 : 1;
}
static std::string Read(const std::string& Path)
{
	std::ifstream F(Path, std::ios::binary);
	return {std::istreambuf_iterator<char>(F), {}};
}
static std::string Fmt(const char* F, double A, double B = 0, double C = 0, double D = 0)
{
	char Buf[256];
	std::snprintf(Buf, sizeof Buf, F, A, B, C, D);
	return Buf;
}

int main(int Argc, char** Argv)
{
	const std::string Root = Argc > 1 ? Argv[1] : "unreal";
	const std::string Data = Root + "/TurnFighterUE/Content/Data/";
	const std::string Ref = Root + "/tests/reference/";
	const std::vector<PlaneSpec> Planes = ParsePlanes(Read(Data + "planes.txt"));
	Check(Planes.size() == 23, "23 planes parsed");
	Terrain World;
	const std::string Bin = Read(Data + "world.bin");
	Check(World.Load(Read(Data + "world.txt"), reinterpret_cast<const uint8_t*>(Bin.data()), Bin.size()), "terrain loads");
	Check(std::fabs(World.HeightAt(0, 0) - World.FieldElevation) < 1e-4 && World.Trees.size() == 5000 && World.Rings.size() == 12, "airfield height, trees, rings");
	double MaxStepErr = 0;
	for (double X = -3900; X < 3900; X += 37.3)
	{
		MaxStepErr = std::max(MaxStepErr, std::fabs(World.HeightAt(X, 911.0) - World.HeightAt(X + 1e-6, 911.0)));
	}
	Check(MaxStepErr < 1e-3, "terrain is continuous");

	for (const PlaneSpec& S : Planes)
	{
		const std::string Raw = Read(Data + "models/" + S.Id + ".tfm");
		Model M;
		const uint8_t* Bytes = reinterpret_cast<const uint8_t*>(Raw.data());
		const bool bLoaded = M.Load(Bytes, Raw.size());
		// Winding must agree with the normals: that decides which side Unreal draws.
		size_t Good = 0, All = 0;
		for (const ModelPart& P : M.Parts)
			for (const ModelSection& Sec : P.Sections)
				for (size_t I = 0; I + 2 < Sec.Index.size(); I += 3)
				{
					const Vec3 A = Sec.Pos[Sec.Index[I]], B = Sec.Pos[Sec.Index[I + 1]], C = Sec.Pos[Sec.Index[I + 2]];
					const Vec3 N = (C - A).Cross(B - A);
					if (N.Length() < 1e-9) continue;
					++All;
					Good += N.Dot(Sec.Normal[Sec.Index[I]] + Sec.Normal[Sec.Index[I + 1]] + Sec.Normal[Sec.Index[I + 2]]) > 0 ? 1 : 0;
				}
		Check(bLoaded && Good > All * 0.97, S.Id + Fmt(" model: %.0f triangles, %.1f%% face outward", double(M.TriangleCount()), 100.0 * Good / std::max<size_t>(All, 1)));
		Model Cut;
		bool bSafe = true;
		for (size_t N = 0; N < Raw.size(); N += 997) bSafe = bSafe && !Cut.Load(Bytes, N);
		if (!bSafe) Check(false, S.Id + " rejects truncated files");

		std::istringstream Pose(Read(Ref + S.Id + "_pose.txt"));
		std::string Line;
		if (Pose.str().empty()) continue;
		ModelPose Mp;
		std::vector<Xform> Out;
		double Worst = 0;
		int WorstPart = -1;
		while (std::getline(Pose, Line))
		{
			std::istringstream Ls(Line);
			std::string Kind;
			int I;
			Ls >> Kind >> I;
			if (Kind == "ch") { Ls >> Mp.Value[I]; continue; }
			if (Out.empty()) M.Evaluate(Mp, Out);
			Xform T;
			for (Vec3* V : {&T.b.x, &T.b.y, &T.b.z, &T.o}) Ls >> V->x >> V->y >> V->z;
			for (const ModelSection& Sec : M.Parts[I].Sections)
				for (size_t K = 0; K < Sec.Pos.size(); K += 7)
				{
					const double E = (T * Sec.Pos[K] - Out[I] * Sec.Pos[K]).Length();
					if (E > Worst) { Worst = E; WorstPart = I; }
				}
		}
		// The Kestrel pilot's arms follow the stick by inverse kinematics in Godot,
		// so blending separate channels only gets them close.
		Check(Worst < (S.Id == "kestrel" ? 0.06 : 0.02), S.Id + Fmt(" moving parts match Godot: worst vertex %.1f mm off (part %.0f)", Worst * 1000, WorstPart));
	}

	// Replay the flights recorded in Godot.
	for (const PlaneSpec& S : Planes)
	{
		std::istringstream In(Read(Ref + S.Id + "_flight.txt"));
		if (In.str().empty()) continue;
		Flight F;
		F.World = &World;
		F.SetPlane(S);
		F.SpawnOnGround({0, World.FieldElevation, World.RunwayHalfLength - 45.0}, 0.0);
		std::string Line;
		double PosErr = 0, AttErr = 0, SpeedErr = 0, FuelErr = 0, T = 0, Path = 0;
		Vec3 Prev = F.Pos;
		while (std::getline(In, Line))
		{
			if (Line[0] == '#') continue;
			std::istringstream Ls(Line);
			double Notch, GearDown, Pitch, Bank, Head, Fuel;
			Vec3 P, V;
			Ls >> T >> F.InPitch >> F.InRoll >> F.InYaw >> F.Throttle >> F.Brakes >> Notch >> GearDown >> P.x >> P.y >> P.z >> V.x >> V.y >> V.z >> Pitch >> Bank >> Head >> Fuel;
			F.FlapNotch = int(Notch);
			F.bGearDown = GearDown > 0.5;
			PosErr = std::max(PosErr, (P - F.Pos).Length());
			SpeedErr = std::max(SpeedErr, (V - F.Velocity).Length());
			if (T > 0) AttErr = std::max({AttErr, std::fabs(Pitch - F.PitchDeg), std::fabs(WrapDeg(Bank - F.BankDeg)), std::fabs(WrapDeg(Head - F.Heading))});
			FuelErr = std::max(FuelErr, std::fabs(Fuel - F.Fuel));
			Path += (F.Pos - Prev).Length();
			Prev = F.Pos;
			for (int I = 0; I < 12; ++I) F.Tick(1.0 / 120.0);
		}
		Check(PosErr < Path * 0.002 && AttErr < 0.5, S.Id + Fmt(" flies like Godot for %.0f s over %.0f m: off by at most %.2f m, %.3f deg", T, Path, PosErr, AttErr) + Fmt(", %.3f m/s, %.3f kg fuel", SpeedErr, FuelErr));
	}

	// Mouse steering, every plane, with wind and gusts.
	for (const PlaneSpec& S : Planes)
	{
		Flight F;
		F.World = &World;
		F.SetPlane(S);
		Weather W;
		MouseAim Aim;
		const double Dt = 1.0 / 120.0;
		// Take off using only the mouse and the throttle.
		F.SpawnOnGround({0, World.FieldElevation, World.RunwayHalfLength - 45.0}, 0.0);
		Aim.Reset(F);
		Aim.AimPitch = 8.0;
		F.Brakes = 0;
		F.Throttle = 1;
		double MaxX = 0, Ground = 0;
		for (double T = 0; T < 45 && !F.bCrashed; T += Dt)
		{
			F.Wind = W.Tick(Dt, F.Agl);
			Aim.Fly(F, Dt);
			F.Tick(Dt);
			if (F.bOnGround) { MaxX = std::max(MaxX, std::fabs(F.Pos.x)); Ground = T; }
			if (F.Agl > 40 && F.bGearDown) { F.ToggleGear(); F.SetFlapNotch(0); }
		}
		const bool bUp = !F.bCrashed && F.Agl > 60 && MaxX < World.RunwayHalfWidth;
		std::string Info = Fmt("takeoff: airborne at %.0f s, %.1f m off the centre line, now at %.0f m", Ground, MaxX, F.Agl);
		if (F.bCrashed) Info += " CRASHED " + F.CrashReason;
		// Turn 90 right and climb a little, then 150 left and level, then descend.
		F.SpawnInAir({0, 1500, 0}, 0.0, std::min(85.0, S.RefSpeed * 1.05) > S.ApproachSpeed(F.Mass()) * 1.2 ? std::min(85.0, S.RefSpeed * 1.05) : S.ApproachSpeed(F.Mass()) * 1.2);
		F.Throttle = 1.0;
		Aim.Reset(F);
		bool bAll = bUp, bStall = false;
		const double Moves[3][2] = {{90, 5}, {-150, -5}, {30, -5}};
		for (const auto& Mv : Moves)
		{
			Aim.Move(Mv[0], Mv[1]);
			double Settled = -1, MaxBank = 0, Over = 0, MaxG = 0;
			for (double T = 0; T < 40 && !F.bCrashed; T += Dt)
			{
				F.Wind = W.Tick(Dt, F.Agl);
				Aim.Fly(F, Dt);
				F.Tick(Dt);
				bStall = bStall || F.bStalled;
				MaxBank = std::max(MaxBank, std::fabs(F.BankDeg));
				MaxG = std::max(MaxG, F.GLoad);
				const double H = WrapDeg(Aim.AimHeading - F.Heading);
				if (Mv[0] * H < 0) Over = std::max(Over, std::fabs(H));
				const double Err = std::hypot(H, Aim.AimPitch - F.PitchDeg);
				if (Err > 4.0) Settled = -1;
				else if (Settled < 0) Settled = T;
			}
			Info += Fmt(" | turn %.0f: %.0f s, overshoot %.1f, %.1f g", Mv[0], Settled, Over, MaxG);
			bAll = bAll && Settled >= 0 && Settled < 36 && Over < 8;
		}
		Check(bAll && !bStall && !F.bCrashed, S.Id + " mouse " + Info + (bStall ? " STALLED" : ""));
	}
	std::printf("%s (%d failed)\n", Fails ? "FAILED" : "ALL PASSED", Fails);
	return Fails ? 1 : 0;
}
