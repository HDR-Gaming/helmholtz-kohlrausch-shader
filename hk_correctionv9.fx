#include "ReShade.fxh"

// Helmholtz-Kohlrausch compensation for HDR10 (ST.2084 PQ, Rec.2020/D65) only.
// Li et al. (2017) CAM16 has no H-K term. The classic path pairs its M with
// the Kim/Park OLED extension (10.1080/15980316.2022.2077849).
// Revised chroma: 10.1002/col.22792. H-K terms: 10.1002/col.22793 and 10.1002/col.22910.
// Keep the two adjustable modes at indices 0 and 1 for existing presets.

uniform int HKModel <
    ui_type = "combo";
    ui_items = "Custom: Hellwig 2023 / 2022 blend\0Custom: CAM16 2017 + OLED HDR\0CAM16 2017 + OLED H-K\0Hellwig 2022 (hue dependent)\0Hellwig 2023 (quadratic)\0";
    ui_label = "CAM16 H-K Model";
    ui_tooltip = "2017 + OLED: a starting point for WOLED or QD-OLED; the H-K extension was studied on both.\n"
                 "2022: try for its explicit hue-dependent H-K term. 2023: try its newer quadratic model.\n"
                 "2022 and 2023 are not tied to a panel type; compare on any HDR10 display and choose by eye.\n"
                 "CAM16 2017 itself has no H-K term. Custom modes add adjustable hue weighting; Custom OLED also has a highlight floor.";
> = 1;

uniform float Strength <
    ui_type = "slider";
    ui_min = -0.50;
    ui_max = 1.50;
    ui_step = 0.01;
    ui_label = "H-K Compensation Strength";
    ui_tooltip = "0: preserve the original look (bypass). 0.25-0.45: a subtler, filmic balance; adjust to taste.\n"
                 "1: target full correction according to the selected model, subject to protection masks and highlight roll-off.\n"
                 "The target is the input's CAM16 J, or equal-Y neutral J if enabled. Negative values boost instead of attenuating.";
> = 0.75;

uniform float HueWeight <
    ui_type = "slider";
    ui_min = 0.00;
    ui_max = 1.00;
    ui_step = 0.05;
    ui_label = "Hue Weight (Custom Modes Only)";
    ui_tooltip = "Custom OLED HDR: 0 = mean hue response, 1 = full hue dependence.\n"
                 "Custom Hellwig: 0 = 2023 quadratic, 1 = 2022 hue dependent.";
> = 0.50;

uniform float WhiteRadius <
    ui_type = "slider";
    ui_min = 0.0;
    ui_max = 12.0;
    ui_step = 0.1;
    ui_label = "Daylight White Lock (delta u'v' x 1000)";
    ui_tooltip = "Protects whites near the 4500-12000 K daylight locus. 3.5 is the default for 10-bit PQ rounding.\n"
                 "Increase for a wider protected range, or use 0 to disable the lock. Neutral greys always pass through.\n"
                 "Protection fades out by three times the radius.";
> = 3.5;

uniform float SkinProtection <
    ui_type = "slider";
    ui_min = 0.0;
    ui_max = 1.0;
    ui_step = 0.01;
    ui_label = "Skin Tone Protection";
    ui_tooltip = "1 preserves typical D65 skin colors (default); 0.5 allows partial correction; 0 disables protection.\n"
                 "This is a chromaticity mask, not face detection; it also protects similar warm colors.";
> = 1.0;

uniform bool EqualizeToNeutralY <
    ui_label = "Target Equal-Y Neutral Lightness";
    ui_tooltip = "Off: Target the input's CAM16 J. On: Target J of a D65 grey at the input's Rec.2020 luminance.";
> = false;

uniform float PaperWhite <
    ui_type = "slider";
    ui_min = 80.0;
    ui_max = 500.0;
    ui_step = 1.0;
    ui_label = "Reference Paper White (nits)";
    ui_tooltip = "Match the game's diffuse white. This sets CAM16 Yw = 100 and anchors the highlight roll-off.";
> = 250.0;

uniform float PeakBrightness <
    ui_type = "slider";
    ui_min = 400.0;
    ui_max = 4500.0;
    ui_step = 10.0;
    ui_label = "Display Peak Brightness (nits)";
    ui_tooltip = "Match the display or tone mapper's HDR peak. H-K correction fades out towards this peak.";
> = 2500.0;

uniform float RolloffStartMult <
    ui_type = "slider";
    ui_min = 0.50;
    ui_max = 2.50;
    ui_step = 0.05;
    ui_label = "Specular Roll-Off Start (x Paper White)";
    ui_tooltip = "1.25 starts the highlight fade at 1.25x paper white (default), subject to the peak cap.\n"
                 "Lower values protect more highlights; higher values allow more correction before the fade.\n"
                 "The fade uses a 50/50 mix of Y and the brightest channel and reaches zero at display peak.";
> = 1.25;

uniform float ShadowProtectNits <
    ui_type = "slider";
    ui_min = 0.0;
    ui_max = 25.0;
    ui_step = 0.5;
    ui_label = "Shadow Protection Ceiling (Rec.2020 Y nits)";
    ui_tooltip = "3 nits is the default for near-black detail. Increase for more shadow protection, or use 0 to disable it.\n"
                 "Protection fades as both input and corrected luminance clear this level.";
> = 3.0;

uniform float BackgroundFactor <
    ui_type = "slider";
    ui_min = 0.05;
    ui_max = 0.50;
    ui_step = 0.01;
    ui_label = "CAM16 Background Factor (n = Yb / Yw)";
    ui_tooltip = "Sets z = 1.48 + sqrt(n) and the background factors for classic CAM16 chroma.";
> = 0.20;

uniform int SurroundMode <
    ui_type = "combo";
    ui_items = "Dark Room (c=0.525, Nc=0.80)\0Dim Room (c=0.59, Nc=0.90)\0Average Room (c=0.69, Nc=1.00)\0";
    ui_label = "Viewing Surround";
    ui_tooltip = "CAM16 surround induction factors. Full adaptation to D65, adapting luminance LA = 40 nits.";
> = 1;

uniform int DebugMode <
    ui_type = "combo";
    ui_items = "Off\0Attenuation Mask (White = 1.0x)\0Split-Screen (Left = Original, Right = H-K)\0";
    ui_label = "Debug / Grading View";
    ui_tooltip = "Attenuation mask: unchanged pixels are 200 nits, darker pixels are attenuated.";
> = 0;

// diag(100 / CAT16(white)) * CAT16 * Rec.2020-to-XYZ, with Yw = 100 and D = 1.
static const float3x3 REC2020_TO_CAM16_ADAPTED = float3x3(
    0.43709755, 0.50987831, 0.05302414,
    0.15444391, 0.76900909, 0.07654700,
    0.01063190, 0.05497354, 0.93439456
);

static const float3x3 REC2020_TO_XYZ = float3x3(
    0.63695805, 0.14461690, 0.16888098,
    0.26270021, 0.67799807, 0.05930172,
    0.00000000, 0.02807269, 1.06098506
);

static const float PQ_M1 = 0.1593017578125;
static const float PQ_M2 = 78.84375;
static const float PQ_C1 = 0.8359375;
static const float PQ_C2 = 18.8515625;
static const float PQ_C3 = 18.6875;

// LA = 40 cd/m^2. Nbb cancels in A/Aw for CAM16 and is absent in Hellwig's Aw.
static const float CAM16_FL     = 0.58480357;
static const float CAM16_FL_025 = 0.87448528;
static const float CAM16_AW     = 34.8706597;

static const int CUSTOM_OLED = 1;
static const int CAM16_2017 = 2;
static const int HELLWIG_2022 = 3;
static const int HELLWIG_2023 = 4;

float3 PQToLinear(float3 pq)
{
    float3 p = pow(saturate(pq), 1.0 / PQ_M2);
    return pow(max(p - PQ_C1, 0.0) / (PQ_C2 - PQ_C3 * p), 1.0 / PQ_M1);
}

float3 LinearToPQ(float3 lin)
{
    float3 y = pow(max(lin, 0.0), PQ_M1);
    return pow((PQ_C1 + PQ_C2 * y) / (1.0 + PQ_C3 * y), PQ_M2);
}

float DistToSegmentSq(float2 p, float2 a, float2 b)
{
    float2 ab = b - a;
    float t = saturate(dot(p - a, ab) / dot(ab, ab));
    float2 d = p - (a + t * ab);
    return dot(d, d);
}

float ChromaticityMask(float3 xyz)
{
    float2 uv = float2(4.0 * xyz.x, 9.0 * xyz.y) / (xyz.x + 15.0 * xyz.y + 3.0 * xyz.z);
    float mask = 1.0;
    if (WhiteRadius > 0.0)
    {
        float2 d45  = float2(0.21532830, 0.49623831);
        float2 d55  = float2(0.20441861, 0.48083772);
        float2 d65  = float2(0.19781595, 0.46842975);
        float2 d80  = float2(0.19191084, 0.45450508);
        float2 d100 = float2(0.18755416, 0.44192762);
        float2 d120 = float2(0.18502962, 0.43349207);
        float dist = DistToSegmentSq(uv, d45, d55);
        dist = min(dist, DistToSegmentSq(uv, d55, d65));
        dist = min(dist, DistToSegmentSq(uv, d65, d80));
        dist = min(dist, DistToSegmentSq(uv, d80, d100));
        dist = min(dist, DistToSegmentSq(uv, d100, d120));
        mask = smoothstep(WhiteRadius, 3.0 * WhiteRadius, 1000.0 * sqrt(dist));
    }

    if (SkinProtection > 0.0)
    {
        // A finite u'v' band around D65 skin swatches, not a whole red/orange hue sector.
        float dist = DistToSegmentSq(uv, float2(0.208, 0.483), float2(0.252, 0.504));
        float skin = 1.0 - smoothstep(0.018, 0.030, sqrt(dist));
        mask *= 1.0 - saturate(SkinProtection) * skin;
    }
    return mask;
}

// Returns (J, J_HK). The cone response here omits the common +0.1 offset.
float2 CAM16Lightness(float3 rgb_p, float cz, float Nc, float Ncb, float chromaFactor)
{
    float3 rgb_a = 400.0 * rgb_p / (rgb_p + 27.13);
    float A = dot(rgb_a, float3(2.0, 1.0, 0.05));
    float J = 100.0 * pow(A / CAM16_AW, cz);
    float a = (rgb_a.r - rgb_a.g) + (rgb_a.b - rgb_a.g) / 11.0;
    float b = (rgb_a.r + rgb_a.g - 2.0 * rgb_a.b) / 9.0;
    float abLen = length(float2(a, b));
    if (abLen < 1e-7)
        return float2(J, J);

    // cos(h) and sin(h) directly from the opponent vector.
    float ch = a / abLen;
    float sh = b / abLen;
    if (HKModel == CUSTOM_OLED || HKModel == CAM16_2017)
    {
        float et = 0.25 * (3.8 - 0.41614684 * ch - 0.90929743 * sh); // cos(h + 2 radians)
        float denom = rgb_a.r + rgb_a.g + 1.05 * rgb_a.b + 0.305;
        float t = (50000.0 / 13.0) * Nc * Ncb * et * abLen / denom;
        float C = pow(t, 0.9) * sqrt(J * 0.01) * chromaFactor;
        float M = C * CAM16_FL_025;
        float f1 = 0.085 + 0.116 * sqrt(max(0.5 * (1.0 - sh), 0.0));
        float f2 = max(2.5 - 0.025 * J, 0.0);
        if (HKModel == CUSTOM_OLED)
        {
            f1 = lerp(0.15884789, f1, saturate(HueWeight));
            f2 = max(f2, 0.25);
        }
        return float2(J, J + 1.107 * f1 * f2 * M);
    }

    float c2 = ch * ch - sh * sh;
    float s2 = 2.0 * sh * ch;
    float c3 = c2 * ch - s2 * sh;
    float s3 = s2 * ch + c2 * sh;
    float c4 = c2 * c2 - s2 * s2;
    float s4 = 2.0 * s2 * c2;
    float et = 1.0 - 0.0582 * ch - 0.0258 * c2 - 0.1347 * c3 + 0.0289 * c4
                   - 0.1475 * sh - 0.0308 * s2 + 0.0385 * s3 + 0.0096 * s4;
    float M = 43.0 * Nc * et * abLen;
    float C = 35.0 * M / CAM16_AW;
    float J_2023 = sqrt(J * J + 66.0 * C);
    if (HKModel == HELLWIG_2023)
        return float2(J, J_2023);

    float fh = 0.792 - 0.160 * ch + 0.132 * c2 - 0.405 * sh + 0.080 * s2;
    float J_2022 = J + fh * pow(C, 0.587);
    return float2(J, HKModel == HELLWIG_2022 ? J_2022 : lerp(J_2023, J_2022, saturate(HueWeight)));
}

float ComputeCAM16HKScale(float3 nitsRGB, float lumaNits)
{
    float c  = (SurroundMode == 0) ? 0.525 : ((SurroundMode == 2) ? 0.69 : 0.59);
    float Nc = (SurroundMode == 0) ? 0.80  : ((SurroundMode == 2) ? 1.00 : 0.90);
    float n = max(BackgroundFactor, 0.01);
    float cz = c * (1.48 + sqrt(n));
    float Ncb = 1.0;
    float chromaFactor = 1.0;
    if (HKModel == CUSTOM_OLED || HKModel == CAM16_2017)
    {
        Ncb = 0.725 * pow(1.0 / n, 0.2);
        chromaFactor = pow(1.64 - pow(0.29, n), 0.73);
    }
    float normalization = CAM16_FL / max(PaperWhite, 1.0);
    float3 rgb_p = pow(mul(REC2020_TO_CAM16_ADAPTED, nitsRGB) * normalization, 0.42);
    float2 lightness = CAM16Lightness(rgb_p, cz, Nc, Ncb, chromaFactor);
    float J_ref = lightness.x;
    if (EqualizeToNeutralY)
    {
        float p = pow(lumaNits * normalization, 0.42);
        float A = 3.05 * 400.0 * p / (p + 27.13);
        J_ref = 100.0 * pow(A / CAM16_AW, cz);
    }

    // Scaling RGB changes chroma as well as J. Solve for the corrected J_HK
    // on the same RGB ray, using x = log2(scale^0.42) to reuse the cone powers.
    float previousError = Strength * log2(lightness.y / J_ref);
    if (abs(previousError) < 1e-5)
        return 1.0;
    float target = log2(lightness.y) - previousError;
    float previousX = 0.0;
    float x = clamp(-previousError / cz, -16.0, 0.42);
    [loop]
    for (int i = 0; i < 3; ++i)
    {
        float2 probe = CAM16Lightness(rgb_p * exp2(x), cz, Nc, Ncb, chromaFactor);
        float error = log2(probe.y) - target;
        float change = error - previousError;
        if (abs(error) < 1e-5 || abs(change) < 1e-6)
            break;

        // Limit the secant step near the flat part of the OLED response.
        float inverseSlope = clamp((x - previousX) / change, 0.5, 10.0);
        previousX = x;
        previousError = error;
        x = clamp(x - error * inverseSlope, -16.0, 0.42);
    }
    return exp2(x / 0.42);
}

float ProtectedScale(float3 nitsRGB)
{
    float peak = max(nitsRGB.r, max(nitsRGB.g, nitsRGB.b));
    if (peak <= 1e-4 || peak == min(nitsRGB.r, min(nitsRGB.g, nitsRGB.b)))
        return 1.0;

    float3 xyz = mul(REC2020_TO_XYZ, nitsRGB);
    float signal = 0.5 * (xyz.y + peak);
    float rolloffStart = min(PaperWhite * RolloffStartMult, 0.8 * PeakBrightness);
    float shadowStart = 0.05 * ShadowProtectNits;
    if (xyz.y <= shadowStart || signal >= PeakBrightness)
        return 1.0;

    float mask = ChromaticityMask(xyz);
    if (mask <= 0.0)
        return 1.0;
    mask *= 1.0 - smoothstep(log2(rolloffStart), log2(PeakBrightness), log2(signal));

    float gain = ComputeCAM16HKScale(nitsRGB, xyz.y);
    gain = min(gain, 10000.0 / peak);
    if (ShadowProtectNits > 0.0)
    {
        // A fade keyed only to input Y can reverse a dark blue ramp under strong attenuation.
        float toe = 1.0 - shadowStart / xyz.y;
        float darkerY = xyz.y * min(1.0, gain);
        float release = smoothstep(log2(shadowStart), log2(ShadowProtectNits), log2(darkerY));
        mask *= lerp(toe * toe, 1.0, release);
    }
    return lerp(1.0, gain, mask);
}

float4 PS_HK_CAM16_HDR10(float4 vpos : SV_Position, float2 texcoord : TEXCOORD) : SV_Target
{
    float4 color = tex2D(ReShade::BackBuffer, texcoord);
    if ((DebugMode == 2 && texcoord.x < 0.5) || (DebugMode != 1 && abs(Strength) < 1e-4))
        return color;

    float3 linRGB = PQToLinear(color.rgb);
    float gain = ProtectedScale(linRGB * 10000.0);
    if (DebugMode == 1)
        return float4(LinearToPQ(float3(gain, gain, gain) * 0.02), color.a);

    // Retain the original PQ codes for whites, protected skin and other bypassed pixels.
    if (gain == 1.0)
        return color;
    return float4(LinearToPQ(linRGB * gain), color.a);
}

technique HK_CAM16_Pro
{
    pass
    {
        VertexShader = PostProcessVS;
        PixelShader  = PS_HK_CAM16_HDR10;
    }
}
