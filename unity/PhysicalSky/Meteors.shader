// Meteors for ValheimSkies (Hidden/ValheimSkies/Meteors in the valheim_physical_sky bundle): up to 12 streaks at once, each
// a thin quad placed on the sky by direction (MeteorsAndComets.cs), drawn right after the skybox so the game's clouds
// pass in front of them. Our own code.
Shader "Hidden/ValheimSkies/Meteors"
{
    SubShader
    {
        Tags { "Queue" = "Background" "RenderType" = "Background" "PreviewType" = "Skybox" }
        Pass
        {
            ZTest LEqual
            ZWrite Off
            Cull Off
            Blend One One

            CGPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma target 3.0
            #include "UnityCG.cginc"

            #define COUNT 12
            float4 _MeteorHeads[COUNT];     // xyz: the head's direction, w: the tail's length (tangent of its angle)
            float4 _MeteorTails[COUNT];     // xyz: the way the tail points, at right angles to the head, w: half the width
            float4 _MeteorColours[COUNT];   // rgb: colour times brightness (all 0: not showing)

            struct Varyings
            {
                float4 position : SV_POSITION;
                float2 local : TEXCOORD0;   // x: from the head, in half widths, negative ahead of it; y: across, -1 to 1
                float along : TEXCOORD1;    // 0 the head, 1 the tail's end
                float height : TEXCOORD2;
                float3 colour : TEXCOORD3;
            };

            static const float2 Corners[6] = { float2(0, 0), float2(0, 1), float2(1, 0), float2(1, 0), float2(0, 1), float2(1, 1) };

            Varyings Vert(uint id : SV_VertexID)
            {
                Varyings o;
                uint meteor = min(id / 6, COUNT - 1);
                float2 corner = Corners[id % 6];
                float4 head = _MeteorHeads[meteor];
                float4 tail = _MeteorTails[meteor];
                o.colour = _MeteorColours[meteor].rgb;

                float x = lerp(-tail.w, head.w, corner.x);
                float y = corner.y * 2.0 - 1.0;
                float3 side = cross(head.xyz, tail.xyz);
                float3 d = head.xyz + tail.xyz * x + side * (y * tail.w);
                o.local = float2(x / max(tail.w, 1e-5), y);
                o.along = x / max(head.w, 1e-5);
                o.height = d.y;
                o.position = mul(UNITY_MATRIX_VP, float4(d, 0.0));  // (w 0: a direction, so the camera's position does not matter)
                #if UNITY_REVERSED_Z
                o.position.z = 0.0;
                #else
                o.position.z = o.position.w;
                #endif
                if (dot(o.colour, 1.0) <= 0.0)
                {
                    o.position = float4(0.0, 0.0, 0.0, 1.0);    // (all six in one place: nothing is drawn)
                }
                return o;
            }

            float4 Frag(Varyings i) : SV_Target
            {
                float along = saturate(i.along);

                // The streak: rounded off ahead of the head, thinning and quickly fading along the tail
                float width = lerp(0.25, 0.16, along);
                float2 off = float2(min(i.local.x, 0.0), i.local.y) / width;
                float streak = 0.8 * exp(-dot(off, off)) * pow(1.0 - along, 2.4);

                // The head: a small round glow
                float r = length(i.local);
                float head = (0.8 * exp(-r * r * 14.0) + 0.22 * exp(-r * 3.5)) * smoothstep(1.0, 0.5, r);

                // White hot at the head, the meteor's own colour behind it
                float brightness = max(i.colour.r, max(i.colour.g, i.colour.b));
                float3 colour = i.colour * streak + lerp(i.colour, brightness.xxx, 0.6) * head;
                colour *= smoothstep(0.0, 0.14, i.height);
                return float4(colour, 0.0);
            }
            ENDCG
        }
    }
}
