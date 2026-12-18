# Helmholtz-Kohlrausch HDR10 shader

A ReShade shader that reduces the predicted Helmholtz-Kohlrausch (H-K) brightness contribution of saturated colors. It is intended for an **HDR10 PQ (ST.2084), Rec.2020/D65** back buffer, not SDR, scRGB, or another HDR encoding.

The shader offers CAM16-based and Hellwig-based models, with controls to protect white, skin-like colors, shadows, and highlights. These protections deliberately limit the correction; the result is a creative and model-dependent approximation, not a guarantee of perceptual accuracy for every display or viewer.

## Installation

1. Install ReShade for the game, including its standard shader headers (`ReShade.fxh`).
2. Copy [`hk_correctionv9.fx`](hk_correctionv9.fx) into the game's ReShade shader directory (typically `reshade-shaders/Shaders`).
3. Reload effects in ReShade and enable **HK_CAM16_Pro**. Use it only when ReShade receives an HDR10 PQ/Rec.2020 image, after the game's tone mapping.
4. Set **Reference Paper White** to the game's diffuse white and **Display Peak Brightness** to the display or tone mapper's HDR peak, both in nits. Set **Viewing Surround** to match the room.

If the game or ReShade uses a different output encoding, do not enable this shader: its PQ decoding and color calculations would be incorrect.

## Choosing settings

The defaults prioritize protection as well as correction. Use the split-screen debug view to compare the original and corrected images.

| Control | Starting guidance |
| --- | --- |
| **H-K Compensation Strength** | `0` bypasses correction and preserves the original look. `0.25-0.45` is a subtler starting range for a balanced, filmic look. `1` targets full correction under the selected model, subject to protections and the solver. The default is `0.75`. |
| **CAM16 H-K Model** | The default is **Custom: CAM16 2017 + OLED HDR**. The two custom modes expose **Hue Weight**. The other options use the non-custom OLED, Hellwig 2022, or Hellwig 2023 H-K formulas. |
| **Daylight White Lock** | `3.5` is the default radius, including allowance for 10-bit PQ rounding. Increase it to protect a wider range of daylight-like whites; `0` disables the lock. Neutral greys pass through regardless. |
| **Skin Tone Protection** | `1` preserves typical D65 skin-like colors; `0.5` allows partial correction and `0` disables protection. This is a color mask, not face detection, so it also affects similar warm colors. |
| **Specular Roll-Off Start** | The default `1.25` starts the highlight fade at 1.25 times paper white, subject to a peak-based cap. Lower values protect more highlights; higher values allow correction to extend further into highlights. |
| **Shadow Protection Ceiling** | The default is `3` nits. Increase it for more near-black protection, or use `0` to disable it. |
| **Target Equal-Y Neutral Lightness** | Off targets the input pixel's CAM16 lightness. On instead targets the lightness of a D65 neutral at the input's Rec.2020 luminance. |
| **CAM16 Background Factor / Viewing Surround** | Control the assumed background and surround. Defaults are `0.20` and **Dim Room**. |
| **Debug / Grading View** | Compare before and after with split-screen, or view the attenuation mask. |

Strength `1` is the full **selected-model target**, not a universal or objectively correct setting. White and skin masks, shadow protection, highlight fade, and numerical limits can prevent the target being reached. Negative strength boosts rather than attenuates the effect; values above `1` go beyond the model target.

## Tone mapper compatibility

The shader sees only the resulting image; it cannot detect the game's tone mapper or any compensation already applied upstream. A separate strength setting is not inherently needed just because a game uses a different RenoDX tone mapper. Tune for the image and creative intent. If an upstream effect explicitly compensates H-K, this shader could apply additional compensation.

Some tone mappers reduce highlight saturation or use cone-based luminance without explicitly correcting H-K. Those operations can still change how much correction is visible, especially in highlights.

## Models and references

- **CAM16 2017 + OLED H-K:** CAM16 provides the underlying color appearance quantities; the H-K term is the OLED extension by Kim and Park. CAM16 itself does not include that term. The custom OLED mode adds adjustable hue weighting and a highlight floor.
- **Hellwig 2022:** `J + f(h) * C^0.587`, using revised chroma.
- **Hellwig 2023:** `sqrt(J^2 + 66 * C)`, using revised chroma.
- **Custom Hellwig blend:** interpolates between the 2023 and 2022 results with **Hue Weight**.

For WOLED and QD-OLED displays, the CAM16 2017 + OLED extension is a reasonable starting point: the OLED extension was studied using both display types. Try Hellwig 2022 if you want its explicitly hue-dependent H-K term, or Hellwig 2023 to compare its newer quadratic model. Neither Hellwig model is restricted to a particular panel type; they can also be compared on an HDR10 LCD or Mini-LED display. Choose based on the image and your viewing conditions, not the year alone. These studies do not establish one universally best model for every HDR gaming display.

The year labels identify the underlying published models and extensions, not a claim that the shader is a certified implementation of a display standard.

References: [Kim and Park OLED extension](https://doi.org/10.1080/15980316.2022.2077849), [revised chroma](https://doi.org/10.1002/col.22792), [Hellwig 2022 H-K term](https://doi.org/10.1002/col.22793), and [Hellwig 2023 H-K term](https://doi.org/10.1002/col.22910).
