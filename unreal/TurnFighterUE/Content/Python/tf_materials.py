"""Builds TurnFighter's materials from code, so no binary assets live in git.

The patterns (panel lines, rivets, grass, waves) are HLSL in Custom nodes: no
textures to buy or download. To change a material, edit it here, raise VERSION
and reopen the editor.
"""
import unreal

VERSION = "1"
FOLDER = "/Game/TurnFighter/Materials"

# Shared noise functions. A struct is the usual way to put functions in a Custom node.
NOISE = """
struct FTf
{
    float Hash(float3 p)
    {
        p = frac(p * 0.3183099 + float3(0.71, 0.113, 0.419));
        p *= 17.0;
        return frac(p.x * p.y * p.z * (p.x + p.y + p.z));
    }
    float Noise(float3 x)
    {
        float3 i = floor(x);
        float3 f = frac(x);
        f = f * f * (3.0 - 2.0 * f);
        return lerp(lerp(lerp(Hash(i), Hash(i + float3(1, 0, 0)), f.x),
                         lerp(Hash(i + float3(0, 1, 0)), Hash(i + float3(1, 1, 0)), f.x), f.y),
                    lerp(lerp(Hash(i + float3(0, 0, 1)), Hash(i + float3(1, 0, 1)), f.x),
                         lerp(Hash(i + float3(0, 1, 1)), Hash(i + float3(1, 1, 1)), f.x), f.y), f.z);
    }
    float Fbm(float3 p)
    {
        return Noise(p) * 0.55 + Noise(p * 2.03) * 0.3 + Noise(p * 4.1) * 0.15;
    }
};
FTf Tf;
"""

# Aircraft paint, after shaders/aircraft_paint.gdshader in the Godot game.
# UV0 = (x, y) and UV1.x = z in metres on the aircraft; Nrm = its normal there.
# Returns colour in rgb and roughness in a.
PAINT = NOISE + """
float3 p = float3(UV0.x, UV0.y, UV1.x);
float3 n = normalize(Nrm.xyz * 2.0 - 1.0);
float3 fw = max(fwidth(p), 1e-5);
float3 spacing = float3(0.95, 0.42, 0.78);
float3 phase = float3(0.47, 0.13, 0.31);
float stagger = (Tf.Hash(floor(float3(p.x / spacing.x, p.y / spacing.y, 0.0))) - 0.5) * 0.18;
float3 q = float3(p.x, p.y, p.z + stagger);
float3 along = float3(abs(n.y) > abs(n.z) ? p.z : p.y, abs(n.x) > abs(n.z) ? p.z : p.x, abs(n.x) > abs(n.y) ? p.y : p.x);
float3 steep = 1.0 - smoothstep(0.5, 0.82, abs(n));
float3 f = frac((q - phase) / spacing);
float3 d = min(f, 1.0 - f) * spacing;
float3 seam = (1.0 - smoothstep(0.00175, 0.00175 + fw * 1.5, d)) * (1.0 - smoothstep(0.0021, 0.0105, fw)) * steep;
float3 t = (frac(along / 0.055) - 0.5) * 0.055;
float3 rd = sqrt((d - 0.014) * (d - 0.014) + t * t);
float3 rivet = (1.0 - smoothstep(0.0017, 0.0042, rd)) * (1.0 - smoothstep(0.0021, 0.0067, fw)) * steep;
float lines = max(seam.x, max(seam.y, seam.z));
float rivets = max(rivet.x, max(rivet.y, rivet.z));
float streak = Tf.Fbm(float3(p.x * 9.0, p.y * 9.0, p.z * 0.9));
float belly = saturate(-p.y / 0.7) * smoothstep(0.2, 0.9, -n.y);
float grime = 0.35 * (0.25 * Tf.Fbm(p * 2.3) + 0.35 * streak * streak + 0.6 * belly * streak);
float chips = smoothstep(0.62, 0.7, Tf.Fbm(p * 38.0)) * smoothstep(0.75, 0.97, -n.z) * 0.4;
float3 col = lerp(Color.rgb, float3(0.35, 0.36, 0.38), chips);
col *= 1.0 - grime * 0.45;
col *= 1.0 - lines * 0.55;
col = lerp(col, col * 1.12 + 0.01, rivets * 0.6);
float rough = lerp(Roughness, 0.75, grime);
rough = lerp(rough, 0.6, lines);
return float4(col, rough);
"""

# World-space normal bent by small height differences between neighbouring pixels.
PAINT_NORMAL = """
float3 p = float3(UV0.x, UV0.y, UV1.x);
float3 n = normalize(Nrm.xyz * 2.0 - 1.0);
float3 fw = max(fwidth(p), 1e-5);
float3 spacing = float3(0.95, 0.42, 0.78);
float3 f = frac((p - float3(0.47, 0.13, 0.31)) / spacing);
float3 d = min(f, 1.0 - f) * spacing;
float3 steep = 1.0 - smoothstep(0.5, 0.82, abs(n));
float3 seam = (1.0 - smoothstep(0.00175, 0.00175 + fw * 1.5, d)) * (1.0 - smoothstep(0.0021, 0.0105, fw)) * steep;
seam.z = 0.0; // the ring seams are staggered in the colour, so leave them flat here
float h = -max(seam.x, seam.y) * 0.08; // centimetres
float3 dx = ddx(WorldPos);
float3 dy = ddy(WorldPos);
float3 r1 = cross(dy, WorldN);
float3 r2 = cross(WorldN, dx);
float det = dot(dx, r1);
float3 grad = sign(det) * (ddx(h) * r1 + ddy(h) * r2);
return normalize(max(abs(det), 1e-8) * WorldN - grad);
"""

# Land: sand by the water, grass, rock on steep slopes, snow on the tops.
# WorldPos is in centimetres. Returns colour in rgb and roughness in a.
TERRAIN = NOISE + """
float3 m = WorldPos / 100.0;
float dist = length(CameraPos - WorldPos) / 100.0;
float big = Tf.Fbm(float3(m.xy * 0.004, 0.0));
float mid = Tf.Fbm(float3(m.xy * 0.045, 3.0));
float fine = lerp(Tf.Fbm(float3(m.xy * 1.3, 7.0)), 0.5, saturate(dist / 400.0));
float tiny = lerp(Tf.Fbm(float3(m.xy * 14.0, 9.0)), 0.5, saturate(dist / 45.0));
float slope = 1.0 - WorldN.z;
float height = m.z + (mid - 0.5) * 14.0 + (big - 0.5) * 30.0;
float3 grass = lerp(float3(0.045, 0.085, 0.02), float3(0.13, 0.125, 0.045), smoothstep(0.35, 0.7, big * 0.6 + mid * 0.4));
float3 forest = float3(0.02, 0.04, 0.014);
grass = lerp(grass, forest, smoothstep(0.5, 0.62, mid) * 0.5);
float3 rock = lerp(float3(0.11, 0.1, 0.09), float3(0.22, 0.2, 0.18), Tf.Fbm(float3(m.xy * 0.2, m.z * 0.6)));
float3 sand = float3(0.42, 0.34, 0.21);
float3 snow = float3(0.8, 0.83, 0.88);
float rocky = saturate(smoothstep(0.06, 0.16, slope + (fine - 0.5) * 0.05) + smoothstep(85.0, 120.0, height));
float3 col = lerp(grass, rock, rocky);
col = lerp(sand, col, smoothstep(2.0, 5.5, m.z + (mid - 0.5) * 3.0));
float white = smoothstep(140.0, 165.0, height) * (1.0 - smoothstep(0.18, 0.32, slope));
col = lerp(col, snow, white);
col *= 0.72 + 0.56 * lerp(fine, tiny, 0.5);
return float4(col, lerp(0.95, 0.6, white));
"""

TERRAIN_NORMAL = NOISE + """
float3 m = WorldPos / 100.0;
float dist = length(CameraPos - WorldPos) / 100.0;
float near1 = 1.0 - saturate(dist / 60.0);
float near2 = 1.0 - saturate(dist / 900.0);
float e = 0.05;
float a = Tf.Fbm(float3(m.xy * 5.0, 1.0));
float ax = Tf.Fbm(float3((m.xy + float2(e, 0.0)) * 5.0, 1.0));
float ay = Tf.Fbm(float3((m.xy + float2(0.0, e)) * 5.0, 1.0));
float b = Tf.Fbm(float3(m.xy * 0.35, 2.0));
float bx = Tf.Fbm(float3((m.xy + float2(e * 10.0, 0.0)) * 0.35, 2.0));
float by = Tf.Fbm(float3((m.xy + float2(0.0, e * 10.0)) * 0.35, 2.0));
float2 g = float2(ax - a, ay - a) * near1 * 1.6 + float2(bx - b, by - b) * near2 * 1.8;
return normalize(WorldN - float3(g, 0.0));
"""

# Sea: seven travelling waves, smoothed out with distance so they do not shimmer.
WATER_NORMAL = """
float2 p = WorldPos.xy / 100.0;
float dist = length(CameraPos - WorldPos) / 100.0;
float2 g = 0.0;
float len = 61.0;
float angle = 0.6;
float steep = 0.055;
for (int i = 0; i < 7; i++)
{
    float2 dir = float2(cos(angle), sin(angle));
    float k = 6.2831853 / len;
    float fade = 1.0 - saturate(dist / (len * 90.0));
    g += dir * cos(dot(dir, p) * k + Seconds * sqrt(9.81 * k)) * steep * fade;
    len *= 0.57;
    angle += 2.17;
    steep *= 0.93;
}
return normalize(float3(-g, 1.0));
"""

WATER = NOISE + """
float2 p = WorldPos.xy / 100.0;
float patches = Tf.Fbm(float3(p * 0.0016, Seconds * 0.004));
return lerp(float3(0.004, 0.018, 0.032), float3(0.008, 0.045, 0.058), patches);
"""

mel = unreal.MaterialEditingLibrary
eal = unreal.EditorAssetLibrary
MP = unreal.MaterialProperty


class Builder:
    def __init__(self, name):
        path = "%s/%s" % (FOLDER, name)
        if eal.does_asset_exist(path):
            eal.delete_asset(path)
        self.mat = unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            name, FOLDER, unreal.Material, unreal.MaterialFactoryNew())
        self.row = 0

    def set(self, **props):
        for key, value in props.items():
            self.mat.set_editor_property(key, value)

    def node(self, cls, **props):
        self.row += 1
        expr = mel.create_material_expression(self.mat, cls, -900 if self.row % 2 else -600, self.row * 90)
        for key, value in props.items():
            expr.set_editor_property(key, value)
        return expr

    def scalar(self, name, default):
        return self.node(unreal.MaterialExpressionScalarParameter, parameter_name=name, default_value=default)

    def color(self, r=0.5, g=0.5, b=0.5):
        return self.node(unreal.MaterialExpressionVectorParameter, parameter_name="Color",
                         default_value=unreal.LinearColor(r, g, b, 1.0))

    def custom(self, code, out, **inputs):
        """A Custom HLSL node; inputs are name=expression."""
        pins = []
        for name in inputs:
            pin = unreal.CustomInput()
            pin.set_editor_property("input_name", name)
            pins.append(pin)
        kind = {1: "CMOT_FLOAT1", 3: "CMOT_FLOAT3", 4: "CMOT_FLOAT4"}[out]
        expr = self.node(unreal.MaterialExpressionCustom, code=code.strip(), inputs=pins,
                         output_type=getattr(unreal.CustomMaterialOutputType, kind))
        for name, source in inputs.items():
            if not mel.connect_material_expressions(source, "", expr, name):
                raise RuntimeError("could not connect %s in %s" % (name, self.mat.get_name()))
        return expr

    def mask(self, source, r=False, g=False, b=False, a=False):
        expr = self.node(unreal.MaterialExpressionComponentMask, r=r, g=g, b=b, a=a)
        mel.connect_material_expressions(source, "", expr, "")
        return expr

    def out(self, expr, prop):
        if not mel.connect_material_property(expr, "", prop):
            raise RuntimeError("could not connect %s in %s" % (prop, self.mat.get_name()))

    def plain_float(self, expr):
        """World positions are double precision in Unreal 5; the shaders here want plain floats."""
        cast = getattr(unreal, "MaterialExpressionTruncateLWC", None)
        if cast is None:
            return expr
        out = self.node(cast)
        mel.connect_material_expressions(expr, "", out, "")
        return out

    def world_pos(self):
        return self.plain_float(self.node(unreal.MaterialExpressionWorldPosition))

    def camera_pos(self):
        return self.plain_float(self.node(unreal.MaterialExpressionCameraPositionWS))

    def surface(self):
        """Inputs for shaders that work in world space."""
        return dict(WorldPos=self.world_pos(),
                    WorldN=self.node(unreal.MaterialExpressionVertexNormalWS))

    def uv(self, index):
        return self.node(unreal.MaterialExpressionTextureCoordinate, coordinate_index=index)

    def save(self):
        mel.recompile_material(self.mat)
        eal.set_metadata_tag(self.mat, "TFVersion", VERSION)
        eal.save_loaded_asset(self.mat)


def _plain(name):
    b = Builder(name)
    b.set(used_with_instanced_static_meshes=True)
    color = b.color()
    b.out(color, MP.MP_BASE_COLOR)
    b.out(b.scalar("Roughness", 0.8), MP.MP_ROUGHNESS)
    b.out(b.scalar("Metallic", 0.0), MP.MP_METALLIC)
    glow = b.node(unreal.MaterialExpressionMultiply)
    mel.connect_material_expressions(color, "", glow, "A")
    mel.connect_material_expressions(b.scalar("Emission", 0.0), "", glow, "B")
    b.out(glow, MP.MP_EMISSIVE_COLOR)
    b.set(two_sided=True)
    b.save()


def _paint(name):
    b = Builder(name)
    b.set(tangent_space_normal=False)
    uv0, uv1 = b.uv(0), b.uv(1)
    nrm = b.node(unreal.MaterialExpressionVertexColor)
    look = b.custom(PAINT, 4, UV0=uv0, UV1=uv1, Nrm=nrm, Color=b.color(), Roughness=b.scalar("Roughness", 0.32))
    b.out(b.mask(look, r=True, g=True, b=True), MP.MP_BASE_COLOR)
    b.out(b.mask(look, a=True), MP.MP_ROUGHNESS)
    b.out(b.scalar("Metallic", 0.15), MP.MP_METALLIC)
    b.out(b.custom(PAINT_NORMAL, 3, UV0=uv0, UV1=uv1, Nrm=nrm, **b.surface()), MP.MP_NORMAL)
    b.save()


def _glass(name):
    b = Builder(name)
    b.set(blend_mode=unreal.BlendMode.BLEND_TRANSLUCENT, two_sided=True,
          translucency_lighting_mode=unreal.TranslucencyLightingMode.TLM_SURFACE)
    b.out(b.color(0.3, 0.45, 0.6), MP.MP_BASE_COLOR)
    b.out(b.scalar("Opacity", 0.2), MP.MP_OPACITY)
    b.out(b.scalar("Roughness", 0.03), MP.MP_ROUGHNESS)
    b.out(b.scalar("Metallic", 0.0), MP.MP_METALLIC)
    b.save()


def _glow(name):
    b = Builder(name)
    b.set(blend_mode=unreal.BlendMode.BLEND_ADDITIVE, shading_model=unreal.MaterialShadingModel.MSM_UNLIT, two_sided=True)
    glow = b.node(unreal.MaterialExpressionMultiply)
    mel.connect_material_expressions(b.color(1.0, 0.4, 0.1), "", glow, "A")
    mel.connect_material_expressions(b.scalar("Emission", 3.0), "", glow, "B")
    b.out(glow, MP.MP_EMISSIVE_COLOR)
    b.out(b.scalar("Opacity", 0.55), MP.MP_OPACITY)
    b.save()


def _terrain(name):
    b = Builder(name)
    b.set(tangent_space_normal=False)
    world = b.surface()
    world["CameraPos"] = b.camera_pos()
    look = b.custom(TERRAIN, 4, **world)
    b.out(b.mask(look, r=True, g=True, b=True), MP.MP_BASE_COLOR)
    b.out(b.mask(look, a=True), MP.MP_ROUGHNESS)
    b.out(b.custom(TERRAIN_NORMAL, 3, **world), MP.MP_NORMAL)
    b.save()


def _water(name):
    b = Builder(name)
    b.set(tangent_space_normal=False)
    pos = b.world_pos()
    time = b.node(unreal.MaterialExpressionTime)
    cam = b.camera_pos()
    b.out(b.custom(WATER, 3, WorldPos=pos, Seconds=time), MP.MP_BASE_COLOR)
    b.out(b.scalar("Roughness", 0.07), MP.MP_ROUGHNESS)
    b.out(b.custom(WATER_NORMAL, 3, WorldPos=pos, CameraPos=cam, Seconds=time), MP.MP_NORMAL)
    b.save()


MATERIALS = {
    "M_TF_Plain": _plain,
    "M_TF_Paint": _paint,
    "M_TF_Glass": _glass,
    "M_TF_Glow": _glow,
    "M_TF_Terrain": _terrain,
    "M_TF_Water": _water,
}


def build_missing():
    """Makes every material that is absent or older than VERSION."""
    made = 0
    for name, make in MATERIALS.items():
        path = "%s/%s" % (FOLDER, name)
        if eal.does_asset_exist(path) and str(eal.get_metadata_tag(eal.load_asset(path), "TFVersion")) == VERSION:
            continue
        try:
            make(name)
            made += 1
        except Exception as err:  # one bad material must not stop the others
            unreal.log_error("TurnFighter: %s failed: %s" % (name, err))
    unreal.log("TurnFighter: %d materials made, %d in total" % (made, len(MATERIALS)))


if __name__ == "__main__":
    build_missing()
