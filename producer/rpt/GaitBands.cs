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
    // Adjacent boundaries closer than this make a pace change of a centimetre per
    // second swing the footfall rate. The walk clip's rate ramps across the
    // walk/run window and the run clip's across the run/sprint window, so a
    // window narrower than twice this value is refused. The value is a floor, not
    // a measurement: half the narrowest gap in Fallback (1.65 to 2.15 m/s), so a
    // derived window is never narrower than one the shipped set would refuse.
    public const double MinimumSeparation = 0.25;
    // The constants this derivation replaces. Kept only for a recording that
    // cannot state its own paces, and that case is logged and counted.
    public static readonly double[] Fallback = new double[]{1.65,2.15,3.8,4.95,6.3};

    // Returns {derived, b0, b1, b2, b3, b4, samples, reason}. Each sample is the
    // actor's speed while the recording named his gait, so the medians are the
    // recorded paces, not a guess about which cluster a speed belongs to.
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
        // A gait the recording never used has no median. Between two recorded
        // gaits it takes the midpoint of their paces, so its clip is defined and
        // the samples on either side keep the clip they were recorded in. Outside
        // the recorded range it is stacked a MinimumSeparation beyond the nearest
        // recorded pace, because no faster or slower pace exists to halve. That
        // stacked clip can then take the upper tail of the fastest recorded gait,
        // and the runtime's DRCCAM counters name the clip each frame selected.
        var known = (bool[])seen.Clone();
        for (int gait = 0; gait < Gaits; gait++) {
            if (known[gait]) continue;
            int below = gait - 1; while (below >= 0 && !known[below]) below--;
            int above = gait + 1; while (above < Gaits && !known[above]) above++;
            if (below >= 0 && above < Gaits) {
                known[gait] = true;
                centre[gait] = (centre[below] + centre[above]) / 2;
            }
        }
        for (int gait = Gaits - 2; gait >= 0; gait--)
            if (!known[gait] && known[gait + 1]) { centre[gait] = centre[gait + 1] - MinimumSeparation; known[gait] = true; }
        for (int gait = 1; gait < Gaits; gait++)
            if (!known[gait] && known[gait - 1]) { centre[gait] = centre[gait - 1] + MinimumSeparation; known[gait] = true; }
        // The walk/run split sits at the midpoint between the two medians, and the
        // window that carries the walk clip's rate runs from the walk median to the
        // run median. Where those medians are closer than 2 * MinimumSeparation the
        // window widens symmetrically about the split, so the split stays on the
        // recorded midpoint and each edge is a whole MinimumSeparation from it. A
        // recording whose walk and run medians coincide therefore gets one 0.5 m/s
        // window centred on the single pace it recorded, and its clip choice still
        // changes at that pace.
        double split = (centre[Walk] + centre[Run]) / 2;
        double walkEdge = Math.Min(centre[Walk], split - MinimumSeparation);
        double runEdge = Math.Max(centre[Run], split + MinimumSeparation);
        // The run edge is shared with the run/sprint pair, so that pair cannot move
        // its lower edge down. Where the run and sprint medians are closer than
        // 2 * MinimumSeparation, the split and the sprint edge rise together and the
        // window runs from the run edge upward at the same 0.5 m/s. A recording
        // whose three medians coincide therefore stacks the ladder a
        // MinimumSeparation per step instead of folding two windows onto one.
        double lope = Math.Max((centre[Run] + centre[Sprint]) / 2, runEdge + MinimumSeparation);
        double sprintEdge = Math.Max(centre[Sprint], lope + MinimumSeparation);
        var bands = new double[]{walkEdge,split,runEdge,lope,sprintEdge};
        // The stance floor wins over the separation floor: a pace below it is not
        // walking, so no boundary may sit under it.
        if (bands[0] < MovingSpeed) bands[0] = MovingSpeed;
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
            + " moving on-foot samples (walk edge, walk/run split, run edge, run/sprint split, sprint edge).";
    }
}
}
