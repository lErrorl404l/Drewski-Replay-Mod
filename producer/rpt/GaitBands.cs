// Gait bands for the walk camera, derived once per replay from the recording.
// The five numbers were constants because a second measurement of the engine's
// own gait speed disagreed by up to 16 percent, so no fixed figure could be
// justified. The recording already names the gait each actor was in and carries
// his velocity, so the bands come from the only place that can state them.
using System;
using System.Collections.Generic;

namespace Bellum {
public static class GaitBands {
    public const int Walk = 0, Run = 1, Sprint = 2, Gaits = 3;
    // The runtime counts a pace above 0.12 m/s as moving, so a sample below it
    // carries no gait.
    public const double MovingSpeed = 0.12;
    // A soldier carried by a vehicle keeps his standing move state while he
    // travels at vehicle speed. The engine's fastest gait measured on the rig is
    // the sprint near 6.3 m/s; 10 m/s is the stated ceiling above which a body
    // is carried, not walking.
    public const double MaximumGaitSpeed = 10.0;
    // Below this many moving samples a median is noise, not a distribution.
    public const int MinimumSamples = 100;
    // Two boundaries closer than this cannot bound a linearConversion range, so
    // a boundary that would sit on its neighbour is raised by this much.
    const double MinimumGap = 0.01;
    // The constants this derivation replaces. Kept only for a recording that
    // cannot state its own paces, and that case is logged and counted.
    public static readonly double[] Fallback = new double[]{1.65,2.15,3.8,4.95,6.3};

    // Returns {derived, b0, b1, b2, b3, b4, samples, reason}. Each sample is the
    // actor's speed while the recording named his gait, so the medians are the
    // recorded paces, not a guess about which cluster a speed belongs to.
    // A gait the replay never used has no median, so its boundary is stacked a
    // MinimumGap above the highest recorded pace: its clip stays defined and
    // unused, and the recorded samples keep the clip they were recorded in.
    public static object[] Derive(IList<double> walk, IList<double> run, IList<double> sprint) {
        var lists = new List<double>[]{ Clean(walk), Clean(run), Clean(sprint) };
        int samples = lists[0].Count + lists[1].Count + lists[2].Count;
        if (samples < MinimumSamples) {
            return Result(false, Fallback, samples, "fewer than "
                + MinimumSamples.ToString(System.Globalization.CultureInfo.InvariantCulture) + " moving samples");
        }
        var centre = new double[Gaits];
        var seen = new bool[Gaits];
        for (int gait = 0; gait < Gaits; gait++) {
            seen[gait] = lists[gait].Count > 0;
            if (seen[gait]) {
                lists[gait].Sort();
                centre[gait] = lists[gait][lists[gait].Count / 2];
            }
        }
        // Fill the gaits the recording never used, upward from the highest pace
        // it did use, and downward from the lowest when no faster pace exists.
        int highest = -1, lowest = -1;
        for (int gait = 0; gait < Gaits; gait++) {
            if (seen[gait]) { if (lowest < 0) lowest = gait; highest = gait; }
        }
        for (int gait = highest + 1; gait < Gaits; gait++) centre[gait] = centre[gait - 1] + MinimumGap;
        for (int gait = lowest - 1; gait >= 0; gait--) centre[gait] = centre[gait + 1] - MinimumGap;
        var bands = new double[]{centre[Walk],(centre[Walk] + centre[Run]) / 2,centre[Run],
            (centre[Run] + centre[Sprint]) / 2,centre[Sprint]};
        if (bands[0] < MovingSpeed) bands[0] = MovingSpeed;
        for (int i = 1; i < bands.Length; i++) if (bands[i] < bands[i - 1] + MinimumGap) bands[i] = bands[i - 1] + MinimumGap;
        return Result(true, bands, samples, "");
    }

    static List<double> Clean(IList<double> speeds) {
        var clean = new List<double>();
        if (speeds == null) return clean;
        for (int i = 0; i < speeds.Count; i++) {
            double value = speeds[i];
            if (Double.IsNaN(value) || Double.IsInfinity(value)) continue;
            if (value >= MovingSpeed && value <= MaximumGaitSpeed) clean.Add(value);
        }
        return clean;
    }

    static object[] Result(bool derived, double[] bands, int samples, string reason) {
        var result = new object[8];
        result[0] = derived;
        for (int i = 0; i < bands.Length; i++) result[i + 1] = bands[i];
        result[6] = samples;
        result[7] = reason;
        return result;
    }

    static string Text(double[] bands) {
        return String.Format(System.Globalization.CultureInfo.InvariantCulture,
            "{0:0.00} {1:0.00} {2:0.00} {3:0.00} {4:0.00} m/s",
            bands[0], bands[1], bands[2], bands[3], bands[4]);
    }

    // One sentence, for the conversion log.
    public static string Text(object[] result) {
        bool derived = (bool)result[0];
        String bands = Text(new double[]{(double)result[1],(double)result[2],(double)result[3],(double)result[4],(double)result[5]});
        int samples = (int)result[6];
        if (!derived) {
            return "Gait bands (fallback): " + bands + " from " + samples.ToString(System.Globalization.CultureInfo.InvariantCulture)
                + " moving on-foot samples; " + (string)result[7] + ".";
        }
        return "Gait bands (derived): " + bands + " from " + samples.ToString(System.Globalization.CultureInfo.InvariantCulture)
            + " moving on-foot samples (walk median, walk/run midpoint, run median, run/sprint midpoint, sprint median).";
    }
}
}
