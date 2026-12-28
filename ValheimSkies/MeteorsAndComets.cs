using UnityEngine;
using UnityEngine.Rendering;

namespace ValheimSkies;

// Meteors and comets in the night sky (section Meteors and Comets), drawn on the main camera right after the skybox, so
// the game's clouds, hills and trees pass in front of them. Each is a small quad placed on the sky by its shader; nothing
// is attached to the camera while there is nothing to see.
//  - Meteors: short streaks at random, most of them faint, a few bright and coloured, now and then a few together from
//    the same direction (unity/PhysicalSky/Meteors.shader). Each player sees their own.
//  - Comet: on some nights one hangs in the sky with its tail away from the sun, drifting slowly
//    (unity/PhysicalSky/Comet.shader). Whether there is one, and what it is like, comes from the world and the number of the
//    night, so every player with the same Comet Chance sees the same one without the server knowing of it.
// Both show only at night, and fade out in rain, mist and storms, in dark places and in dungeons.
internal static class MeteorsAndComets
{
    private const CameraEvent Event = CameraEvent.AfterSkybox;
    private const float FadeSeconds = 4f;
    private const float NightStarts = -0.02f;   // the height of the sun (its direction's y) under which they can show
    private const int MaxMeteors = 12;  // (COUNT in Meteors.shader)

    private const float ShowerChance = 0.1f;    // how often a meteor brings a few more with it
    private const int ShowerLeast = 2, ShowerMost = 4;

    private static readonly int SkyboxSunDirId = Shader.PropertyToID("_SkyboxSunDir");
    private static readonly int CometHeadId = Shader.PropertyToID("_CometHead");
    private static readonly int CometTailId = Shader.PropertyToID("_CometTail");
    private static readonly int CometColourId = Shader.PropertyToID("_CometColour");
    private static readonly int MeteorHeadsId = Shader.PropertyToID("_MeteorHeads");
    private static readonly int MeteorTailsId = Shader.PropertyToID("_MeteorTails");
    private static readonly int MeteorColoursId = Shader.PropertyToID("_MeteorColours");

    // Where the sun is at midnight: under the horizon toward +Z (EnvMan.SetEnv, with the weathers' usual sun angle, 60).
    // The moon, opposite it, crosses the -Z half of the sky, so comets keep to the +Z half
    private static readonly Vector3 MidnightSun = new Vector3(0f, -0.866f, 0.5f);

    private struct Meteor
    {
        public Vector3 start, heading;  // unit vectors at right angles
        public float age, seconds;      // age below 0: still to come
        public float speed;             // radians a second
        public float tail, width, brightness;
        public Color colour;
    }

    internal struct Comet
    {
        public bool shows;
        public float azimuth, altitude, drift;  // degrees; drift a day
        public float length, bend, brightness, streaks;
        public Color colour;
    }

    private static readonly Meteor[] meteors = new Meteor[MaxMeteors];
    private static readonly Vector4[] heads = new Vector4[MaxMeteors], tails = new Vector4[MaxMeteors], colours = new Vector4[MaxMeteors];
    private static readonly CommandBuffer commands = new CommandBuffer { name = "ValheimSkies meteors and comet" };

    private static Material meteorMaterial, cometMaterial;
    private static bool loadFailed;
    private static Camera camera;
    private static bool drawingMeteors, drawingComet;

    private static bool cleared = true; // nothing kept from a night: no meteors, no comet, nothing drawn
    private static float clear = -1f;   // how clear the weather is, eased
    private static Comet comet;
    private static long cometWorld, cometNight = long.MinValue;
    private static int cometChance = -1;
    private static float cometFade;

    public static void Tick()
    {
        Camera main = Camera.main;
        EnvMan env = EnvMan.instance;
        Player player = Player.m_localPlayer;
        bool wantMeteors = MainConfig.meteors.Value, wantComet = MainConfig.comets.Value;
        if (!MainConfig.modEnabled.Value || (!wantMeteors && !wantComet) || main == null || env == null || player == null || ZNet.instance == null || !Load())
        {
            Clear();
            return;
        }

        // In as the sun sets, fully once it is about 9 degrees under the horizon; nothing to do by day
        Vector4 sun = Shader.GetGlobalVector(SkyboxSunDirId);
        float sunHeight = sun.sqrMagnitude > 1e-6f ? ((Vector3)sun).normalized.y : 1f;
        if (sunHeight >= NightStarts)
        {
            Clear();
            return;
        }

        cleared = false;
        float dt = Time.deltaTime;
        bool inside = player.InInterior();
        float clearNow = inside ? 0f : PhysicalSky.Clearness(env.GetCurrentEnvironment());
        clear = clear < 0f || inside ? clearNow : Mathf.Lerp(clear, clearNow, 1f - Mathf.Exp(-dt / FadeSeconds));
        float shows = clear * Mathf.SmoothStep(0f, 1f, Mathf.InverseLerp(NightStarts, -0.15f, sunHeight));

        bool anyMeteors = TickMeteors(wantMeteors, shows, main, dt);
        bool anyComet = TickComet(wantComet, shows, env, dt);
        Attach(main, anyMeteors, anyComet);
    }

    public static void Shutdown()
    {
        Clear();
        commands.Release();
        if (meteorMaterial != null)
        {
            Object.Destroy(meteorMaterial);
        }
        if (cometMaterial != null)
        {
            Object.Destroy(cometMaterial);
        }
        meteorMaterial = cometMaterial = null;
    }

    private static void Clear()
    {
        if (cleared)
        {
            return;
        }
        cleared = true;
        Detach();
        clear = -1f;
        cometFade = 0f;
        cometNight = long.MinValue;
        System.Array.Clear(meteors, 0, meteors.Length);
    }

    // ---- Meteors ----

    private static bool TickMeteors(bool want, float shows, Camera main, float dt)
    {
        if (!want || shows < 0.01f)
        {
            System.Array.Clear(meteors, 0, meteors.Length);
            return false;
        }

        // The ones that come along in showers count toward the number a minute
        float perMinute = Mathf.Max(0f, MainConfig.meteorFrequency.Value) / (1f + ShowerChance * (ShowerLeast + ShowerMost) * 0.5f);
        if (Random.value < 1f - Mathf.Exp(-perMinute / 60f * Mathf.Min(dt, 0.5f)))
        {
            Spawn(main.transform.forward);
        }

        float brightness = shows * Mathf.Clamp(MainConfig.meteorBrightness.Value, 0f, 2f);
        bool any = false;
        for (int i = 0; i < MaxMeteors; i++)
        {
            colours[i] = Vector4.zero;
            ref Meteor m = ref meteors[i];
            if (m.seconds <= 0f)
            {
                continue;
            }
            m.age += dt;
            if (m.age >= m.seconds)
            {
                m.seconds = 0f;
                continue;
            }
            if (m.age < 0f)
            {
                continue;
            }

            float life = m.age / m.seconds;
            float travelled = m.age * m.speed;
            float cos = Mathf.Cos(travelled), sin = Mathf.Sin(travelled);
            Vector3 head = m.start * cos + m.heading * sin;
            Vector3 back = m.start * sin - m.heading * cos;
            // The tail grows out behind it as it goes and draws in as it burns out
            float dying = Mathf.SmoothStep(0f, 1f, Mathf.InverseLerp(0.6f, 1f, life));
            float tail = Mathf.Min(travelled, m.tail) * (1f - 0.5f * dying);
            float strength = Mathf.SmoothStep(0f, 1f, life / 0.25f) * (1f - dying) * m.brightness * brightness;

            heads[i] = new Vector4(head.x, head.y, head.z, Mathf.Max(Mathf.Tan(tail), 0.0005f));
            tails[i] = new Vector4(back.x, back.y, back.z, m.width);
            Color colour = m.colour * strength;
            colours[i] = new Vector4(colour.r, colour.g, colour.b, 0f);
            any |= strength > 0f;
        }
        if (any)
        {
            meteorMaterial.SetVectorArray(MeteorHeadsId, heads);
            meteorMaterial.SetVectorArray(MeteorTailsId, tails);
            meteorMaterial.SetVectorArray(MeteorColoursId, colours);
        }
        return any;
    }

    private static void Spawn(Vector3 view)
    {
        // A little over half of them near where the player faces, as most would otherwise fall behind them unseen
        float azimuth = Random.value < 0.55f ? Mathf.Atan2(view.x, view.z) * Mathf.Rad2Deg + Random.Range(-55f, 55f) : Random.Range(0f, 360f);
        float altitude = Mathf.Lerp(18f, 75f, Mathf.Sqrt(Random.value) * Random.Range(0.6f, 1f));
        float slant = Random.Range(-80f, 80f);  // from straight down
        Add(azimuth, altitude, slant, 0f);

        if (Random.value < ShowerChance)
        {
            int more = Random.Range(ShowerLeast, ShowerMost + 1);
            float wait = 0f;
            for (int i = 0; i < more; i++)
            {
                wait += Random.Range(0.25f, 1.3f);
                Add(azimuth + Random.Range(-28f, 28f), Mathf.Clamp(altitude + Random.Range(-14f, 14f), 15f, 80f), slant + Random.Range(-10f, 10f), wait);
            }
        }
    }

    private static void Add(float azimuth, float altitude, float slant, float wait)
    {
        for (int i = 0; i < MaxMeteors; i++)
        {
            if (meteors[i].seconds > 0f)
            {
                continue;
            }
            Vector3 start = Direction(azimuth, altitude);
            Vector3 right = Vector3.Cross(Vector3.up, start).normalized;
            Vector3 down = Vector3.Cross(start, right) * -1f;
            float angle = slant * Mathf.Deg2Rad;

            Meteor m = new Meteor
            {
                start = start,
                heading = (down * Mathf.Cos(angle) + right * Mathf.Sin(angle)).normalized,
                age = -wait,
            };
            if (Random.value < 0.12f)
            {
                // A bright one: slower, longer and coloured
                m.seconds = Random.Range(1.3f, 2.2f);
                m.speed = Random.Range(14f, 24f) * Mathf.Deg2Rad;
                m.tail = Random.Range(14f, 22f) * Mathf.Deg2Rad;
                m.width = Random.Range(0.011f, 0.016f);
                m.brightness = Random.Range(1.3f, 1.9f);
                m.colour = Random.value < 0.5f ? new Color(0.62f, 1f, 0.72f) : new Color(1f, 0.76f, 0.5f);
            }
            else
            {
                float size = Random.value * Random.value;   // most of them small
                m.seconds = Random.Range(0.45f, 0.8f) + size * 0.5f;
                m.speed = Random.Range(20f, 38f) * Mathf.Deg2Rad;
                m.tail = Mathf.Lerp(7f, 14f, size) * Mathf.Deg2Rad;
                m.width = Mathf.Lerp(0.006f, 0.009f, size);
                m.brightness = Mathf.Lerp(0.5f, 1.2f, size);
                m.colour = Color.Lerp(new Color(0.85f, 0.93f, 1f), new Color(1f, 0.97f, 0.9f), Random.value);
            }
            meteors[i] = m;
            return;
        }
    }

    // ---- The comet ----

    private static bool TickComet(bool want, float shows, EnvMan env, float dt)
    {
        // Nights are counted from noon to noon, so one does not change at midnight
        double days = ZNet.instance.GetTimeSeconds() / env.m_dayLengthSec + 0.5;
        long night = (long)System.Math.Floor(days);
        long world = ZNet.instance.GetWorldUID();
        int chance = MainConfig.cometChance.Value;

        // Another night's comet (or another chance) takes over only once the one showing has faded out
        bool current = night == cometNight && world == cometWorld && chance == cometChance;
        if (!current && cometFade <= 0f)
        {
            comet = CometFor(world, night, chance);
            cometWorld = world;
            cometNight = night;
            cometChance = chance;
            current = true;
        }
        cometFade = Mathf.MoveTowards(cometFade, want && current && comet.shows ? 1f : 0f, dt / FadeSeconds);

        float strength = cometFade * shows * comet.brightness * Mathf.Clamp(MainConfig.cometBrightness.Value, 0f, 2f);
        if (strength < 0.01f)
        {
            return false;
        }

        float sinceMidnight = (float)(days - cometNight) - 0.5f;
        Vector3 head = Direction(comet.azimuth + comet.drift * sinceMidnight, comet.altitude);
        Vector3 tail = (head * Vector3.Dot(head, MidnightSun) - MidnightSun).normalized;
        Color colour = comet.colour * strength;
        cometMaterial.SetVector(CometHeadId, new Vector4(head.x, head.y, head.z, Mathf.Tan(comet.length * Mathf.Deg2Rad)));
        cometMaterial.SetVector(CometTailId, new Vector4(tail.x, tail.y, tail.z, comet.bend));
        cometMaterial.SetVector(CometColourId, new Vector4(colour.r, colour.g, colour.b, comet.streaks));
        return true;
    }

    // The comet of a night in a world: the same for everyone. The chance only decides whether it shows, so the same night
    // has the same comet whatever the chance is
    internal static Comet CometFor(long world, long night, int chance)
    {
        ulong state = unchecked((ulong)world * 0x9E3779B97F4A7C15UL ^ (ulong)night * 0xD1B54A32D192ED03UL);
        Comet c = new Comet
        {
            shows = Roll(ref state) * 100f < chance,
            azimuth = Mathf.Lerp(-50f, 50f, Roll(ref state)),
            altitude = Mathf.Lerp(22f, 45f, Roll(ref state)),
            drift = (Roll(ref state) < 0.5f ? -1f : 1f) * Mathf.Lerp(20f, 40f, Roll(ref state)),
            length = Mathf.Lerp(26f, 40f, Roll(ref state)),
            bend = (Roll(ref state) < 0.5f ? -1f : 1f) * Mathf.Lerp(0.05f, 0.16f, Roll(ref state)),
            brightness = Mathf.Lerp(1f, 1.35f, Roll(ref state)),
            streaks = Roll(ref state),
        };
        c.colour = Color.Lerp(new Color(0.88f, 0.96f, 1f), new Color(1f, 0.97f, 0.9f), Roll(ref state));
        return c;
    }

    // The next number from 0 up to 1 (SplitMix64: the same on every machine, unlike Unity's shared Random)
    private static float Roll(ref ulong state)
    {
        unchecked
        {
            state += 0x9E3779B97F4A7C15UL;
            ulong z = state;
            z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL;
            z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL;
            z ^= z >> 31;
            return (z >> 40) / 16777216f;
        }
    }

    // ---- Drawing ----

    // Azimuth from +Z toward +X, altitude above the horizon, in degrees
    private static Vector3 Direction(float azimuth, float altitude)
    {
        float a = azimuth * Mathf.Deg2Rad, h = altitude * Mathf.Deg2Rad;
        return new Vector3(Mathf.Sin(a) * Mathf.Cos(h), Mathf.Sin(h), Mathf.Cos(a) * Mathf.Cos(h));
    }

    private static void Attach(Camera main, bool anyMeteors, bool anyComet)
    {
        if (main == camera && anyMeteors == drawingMeteors && anyComet == drawingComet)
        {
            return;
        }
        Detach();
        if (!anyMeteors && !anyComet)
        {
            return;
        }
        if (anyComet)
        {
            commands.DrawProcedural(Matrix4x4.identity, cometMaterial, 0, MeshTopology.Triangles, 6);
        }
        if (anyMeteors)
        {
            commands.DrawProcedural(Matrix4x4.identity, meteorMaterial, 0, MeshTopology.Triangles, 6 * MaxMeteors);
        }
        camera = main;
        drawingMeteors = anyMeteors;
        drawingComet = anyComet;
        camera.AddCommandBuffer(Event, commands);
    }

    private static void Detach()
    {
        if (camera != null)
        {
            camera.RemoveCommandBuffer(Event, commands);
        }
        camera = null;
        commands.Clear();
        drawingMeteors = drawingComet = false;
    }

    private static bool Load()
    {
        if (meteorMaterial != null)
        {
            return true;
        }
        if (loadFailed)
        {
            return false;
        }
        loadFailed = true;
        Shader meteor = PhysicalSky.LoadShader("meteors.shader"), cometShader = PhysicalSky.LoadShader("comet.shader");
        if (meteor == null || cometShader == null)
        {
            Jotunn.Logger.LogError($"[{ValheimSkiesMod.PluginName}] The meteors and comet were not found in the asset bundle. They stay off.");
            return false;
        }
        if (!meteor.isSupported || !cometShader.isSupported)
        {
            Jotunn.Logger.LogWarning($"[{ValheimSkiesMod.PluginName}] Meteors and comets are not supported with this graphics API ({SystemInfo.graphicsDeviceType}). They stay off.");
            return false;
        }
        meteorMaterial = new Material(meteor) { hideFlags = HideFlags.HideAndDontSave };
        cometMaterial = new Material(cometShader) { hideFlags = HideFlags.HideAndDontSave };
        loadFailed = false;
        return true;
    }
}
