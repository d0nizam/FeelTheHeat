// Bends the finished picture over the flames along the derivatives of three noise layers.
// Lengths are in game units.
#ifdef GL_ES
precision LOVE_HIGHP_OR_MEDIUMP float;
#endif

// IMPORTANT: No equals sign on these lines, not in a comment either: on phones Steamodded removes
// "extern" from a line that has one, and the shader does nothing.
extern vec2 size;      // the screen
extern vec4 heat;      // x, y of the base, half width, strength
extern float high;     // height
extern float wild;     // width of the waves above the flames' limit
extern vec4 risen;     // offsets of the three layers, phase of the sway
extern float block;    // pixel size of the pixelated look, 0 for the smooth one
extern Image threads;  // noise: its value in r, its x and y derivatives in g and b

vec3 noise(vec2 p)
{
    vec3 n = Texel(threads, p / 16.).rgb;
    return vec3(n.r, (n.gb - 0.5) * 4.);
}

mediump vec4 effect(mediump vec4 colour, Image tex, mediump vec2 coarse, mediump vec2 screen)
{
    // NOTE: The coordinates passed to effect() are mediump, not precise enough on phones.
    vec2 tc = VaryingTexCoord.xy;
    vec2 p = tc * size;
    if (block > 0.) p = (floor(p / block) + 0.5) * block;
    float up = heat.y - p.y;
    // the column: narrower over the flames, wider above, swaying
    float half_width = heat.z * (1. - 0.16 * smoothstep(0., 1.2, up)) + 0.14 * max(up, 0.);
    float across = (p.x - heat.x - 0.05 * up * sin(risen.w + up * 0.55)) / half_width;
    float hot = heat.w * (1. - smoothstep(0.4, 1.1, abs(across))) * smoothstep(-0.3, 0.7, up) * (1. - smoothstep(0.25 * high, high, up));
    // fades out at the edges of the screen
    vec2 rim = min(p, size - p);
    hot *= smoothstep(0., 0.8, min(rim.x, rim.y));
    vec4 here = Texel(tex, tc);
    if (hot < 0.01) return here;

    // the slow layer shifts the other two
    vec3 push = noise(vec2(p.x * 0.7, p.y * 0.6 + risen.x));
    p.x += 0.35 * (push.x - 0.5);
    vec3 far = noise(vec2(p.x * 2.1, p.y * 0.95 + risen.y)), near = noise(vec2(p.x * 4.7 + 9., p.y * 2.3 + risen.z));
    float right = 2.1 * far.y + 2.115 * near.y;
    vec2 bend = -0.0434 * hot * vec2(right * (1. + 0.245 * push.y), 0.6 * (0.95 * far.z + 1.035 * near.z + 0.21 * right * push.z));
    vec2 melt = -0.0434 * hot * wild * vec2(0.7, 0.36) * push.yz;
    vec3 seen;
    if (block > 0.) seen = Texel(tex, clamp(tc + floor((bend + melt) / block + 0.5) * block / size, 0., 1.)).rgb;
    else {
        // three samples along the bend, against aliasing
        vec2 to = bend / size, from = tc + melt / size;
        seen = Texel(tex, clamp(from + to * 0.7, 0., 1.)).rgb * 0.3
             + Texel(tex, clamp(from + to, 0., 1.)).rgb * 0.4
             + Texel(tex, clamp(from + to * 1.3, 0., 1.)).rgb * 0.3;
    }
    return vec4(seen * (1. + 0.05 * hot * (far.x + 0.45 * near.x - 0.72)), here.a);
}
