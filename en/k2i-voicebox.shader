// K2I Voice Box - procedural shader for OBS Studio (obs-shaderfilter)
// Works with Audio Move (move-transition) or its built-in voice simulation.

uniform bool modo_demo<
    string label = "Simulate voice (demo mode)";
> = true;

uniform float nivel_audio<
    string label = "Audio level (link to Audio Move)";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 1.0;
    float step = 0.01;
> = 0.65;

uniform float velocidad_demo<
    string label = "Simulation speed";
    string widget_type = "slider";
    float minimum = 0.2;
    float maximum = 3.0;
    float step = 0.05;
> = 1.0;

uniform bool mostrar_botones<
    string label = "Show indicators (NORMAL/AUTO/PURSUIT)";
> = true;

uniform int modo_operacion<
    string label = "Active mode (0=None, 1=Normal, 2=Auto, 3=Pursuit)";
    string widget_type = "slider";
    int minimum = 0;
    int maximum = 3;
    int step = 1;
> = 2;

uniform float4 color_led<
    string label = "LED color (red=KITT, amber=KARR)";
> = { 1.0, 0.07, 0.03, 1.0 };

uniform float escala<
    string label = "Scale";
    string widget_type = "slider";
    float minimum = 0.4;
    float maximum = 2.0;
    float step = 0.05;
> = 1.0;

uniform float intensidad_brillo<
    string label = "Glow / bloom";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 2.5;
    float step = 0.05;
> = 1.15;

uniform float intensidad_scanlines<
    string label = "Scanline strength";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 1.0;
    float step = 0.05;
> = 0.35;

uniform float curvatura_crt<
    string label = "CRT curvature";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 0.5;
    float step = 0.02;
> = 0.14;

uniform float opacidad_fondo<
    string label = "Dark panel opacity";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 1.0;
    float step = 0.05;
> = 1.0;

// --- Helpers ---

float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float simularVoz(float t) {
    // Syllable rhythm with natural pauses, like a voice modulator
    float frase = sin(t * 1.35) * 0.5 + 0.5;
    float pausa = smoothstep(0.16, 0.40, sin(t * 0.72 + sin(t * 0.29) * 1.4) * 0.5 + 0.5);
    float s1 = sin(t * 11.4) * 0.5 + 0.5;
    float s2 = sin(t * 17.9 + 1.3) * 0.5 + 0.5;
    float s3 = sin(t * 6.2 + 2.6) * 0.5 + 0.5;
    float silabas = s1 * 0.45 + s2 * 0.30 + s3 * 0.25;
    float nivel = pausa * (0.25 + 0.75 * frase) * (0.35 + 0.65 * silabas);
    return clamp(0.12 + nivel * 0.88, 0.0, 1.0);
}

// Color of each indicator (no local arrays: OpenGL does not convert them well)
float3 colorBoton(int b) {
    if (b == 0)
        return float3(0.08, 0.95, 0.32); // NORMAL (green)
    if (b == 1)
        return float3(1.00, 0.65, 0.05); // AUTO (amber)
    return float3(1.00, 0.10, 0.08);     // PURSUIT (red)
}

float4 mainImage(VertData v_in) : TARGET {
    float4 fuente = image.Sample(textureSampler, v_in.uv);

    // 1. Optional CRT curvature
    float2 uv = v_in.uv;
    if (curvatura_crt > 0.001) {
        float2 cc = uv - 0.5;
        float dist2 = dot(cc, cc);
        uv = uv + cc * dist2 * curvatura_crt;
    }

    // Bezel cut where the curvature leaves [0, 1]
    float en_pantalla = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);

    // 2. Centered coordinates with aspect correction
    float aspect = uv_size.x / max(uv_size.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0) / max(escala, 0.1);

    // 3. Current amplitude
    float t = elapsed_time * velocidad_demo;
    float amp_base = modo_demo ? simularVoz(t) : saturate(nivel_audio);

    // Move the voice box up a little when the indicators are shown
    float y_offset = mostrar_botones ? -0.065 : 0.0;
    float2 pv = float2(p.x, p.y - y_offset);

    // 4. Smoked acrylic background with vignette
    float vig = 1.0 - dot((uv - 0.5) * 1.25, (uv - 0.5) * 1.25);
    float3 fondo_panel = float3(0.015, 0.012, 0.014) * clamp(vig, 0.25, 1.0);

    // 5. The 3 LED columns
    float3 leds_color = float3(0.0, 0.0, 0.0);
    float3 leds_glow = float3(0.0, 0.0, 0.0);

    float col_spacing = 0.195;
    float step_y = 0.041;
    float2 led_half_size = float2(0.072, step_y * 0.34);
    float led_radius = 0.007;

    // Overexposed core color (warm pinkish white for red, cream for amber)
    float3 hot_core = lerp(color_led.rgb, float3(1.0, 0.92, 0.85), 0.72);

    // Unlit LED (very dark red, visible under the glass)
    float3 superficie_apagada = color_led.rgb * 0.075 + float3(0.01, 0.005, 0.005);

    for (int c = -1; c <= 1; c++) {
        float col_x = float(c) * col_spacing;
        float max_idx = (c == 0) ? 8.0 : 6.0; // 16 LEDs in the center, 12 on the sides

        // The side columns follow the center one, lower and slightly varied
        float col_amp = amp_base;
        if (c != 0) {
            float var_lat = modo_demo ? (0.92 + 0.08 * sin(t * 9.5 + float(c) * 1.7)) : 1.0;
            col_amp = saturate(amp_base * 0.74 * var_lat);
        }

        // Wide glow: comes from the whole bar of lit LEDs (not from each LED),
        // so it doesn't break into stripes beside the column
        float encendidos = 0.0;
        for (int i = 0; i < 8; i++) {
            if (float(i) < max_idx) {
                float pos_i = (float(i) + 0.5) / max_idx;
                encendidos += smoothstep(pos_i - 0.06, pos_i + 0.04, col_amp);
            }
        }
        float alto_barra = max(encendidos - 0.5, 0.0) * step_y + led_half_size.y;
        float d_barra = sdRoundBox(float2(pv.x - col_x, pv.y), float2(led_half_size.x, alto_barra), led_radius);
        leds_glow += color_led.rgb * exp(-max(d_barra, 0.0) * 9.5) * 0.22 * saturate(encendidos) * intensidad_brillo;

        // Nearest row, counting down and up from the center
        // (row j at y = (j + 0.5) * step_y, j from -max_idx to max_idx - 1).
        // Three rows on each side are added too, so an LED's close glow is
        // not cut off halfway to its neighbor.
        float j0 = floor(pv.y / step_y);

        for (int k = -3; k <= 3; k++) {
            float j = j0 + float(k);
            if (j < -max_idx || j > max_idx - 1.0)
                continue;

            // Index from the center (0 = closest to the center)
            float idx = (j >= 0.0) ? j : (-j - 1.0);
            float led_center_y = (j + 0.5) * step_y;

            float2 local_p = float2(pv.x - col_x, pv.y - led_center_y);
            float d = sdRoundBox(local_p, led_half_size, led_radius);

            // Soft turn-on threshold for this segment
            float led_pos = (idx + 0.5) / max_idx;
            float lit = smoothstep(led_pos - 0.06, led_pos + 0.04, col_amp);

            // Sharp mask of the LED body
            float mask = 1.0 - smoothstep(-0.002, 0.003, d);

            // Inner LED gradient (brightest at the middle of each pad)
            float2 rel = local_p / led_half_size;
            float centro_led = exp(-dot(rel, rel) * 1.35);
            float3 superficie_encendida = lerp(color_led.rgb * 1.15, hot_core * 1.35, centro_led);

            leds_color += mask * lerp(superficie_apagada, superficie_encendida, lit);

            // Close glow / analog bloom bleeding outward
            float glow_cercano = exp(-max(d, 0.0) * 28.0) * 0.55;
            leds_glow += color_led.rgb * glow_cercano * lit * intensidad_brillo;
        }
    }

    // 6. Mode indicators (NORMAL / AUTO / PURSUIT)
    float3 botones_color = float3(0.0, 0.0, 0.0);
    if (mostrar_botones) {
        float btn_y = 0.365;
        float2 btn_size = float2(0.072, 0.042);

        for (int b = 0; b < 3; b++) {
            float bx = float(b - 1) * col_spacing;
            float2 bp = float2(p.x - bx, p.y - btn_y);
            float db = sdRoundBox(bp, btn_size, 0.008);

            float activo = (modo_operacion == (b + 1)) ? 1.0 : 0.0;
            float cuerpo = 1.0 - smoothstep(-0.002, 0.003, db);

            // Glowing inner edge, like an 80s backlit switch
            float borde = smoothstep(-0.011, -0.005, db) * cuerpo;
            float brillo_btn = lerp(0.10, 1.0, activo);

            float3 col_b = colorBoton(b);
            float3 relleno = lerp(col_b * 0.45, lerp(col_b, float3(1.0, 0.96, 0.9), 0.35), borde);
            botones_color += cuerpo * relleno * brillo_btn;

            // Glow of the active indicator
            float glow_b = exp(-max(db, 0.0) * 24.0) * 0.45 * activo * intensidad_brillo;
            botones_color += col_b * glow_b;
        }
    }

    // 7. Compositing: panel and lights get the scanlines; the original source
    //    shows through undarkened where the panel is transparent
    float scan_mult = 1.0;
    if (intensidad_scanlines > 0.001) {
        float scan = sin(uv.y * uv_size.y * 3.14159) * 0.5 + 0.5;
        scan_mult = lerp(1.0, 0.55 + 0.45 * scan, intensidad_scanlines);
    }

    float3 luces = (leds_color + leds_glow + botones_color) * en_pantalla;
    float3 panel = fondo_panel * en_pantalla * scan_mult;

    float3 final_rgb = lerp(fuente.rgb, panel, opacidad_fondo) + luces * scan_mult;
    float final_a = max(fuente.a, saturate(opacidad_fondo * en_pantalla + length(luces)));
    return float4(final_rgb, final_a);
}
