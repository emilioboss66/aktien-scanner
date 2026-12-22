// Rechenkern fuer Scanner UND Test. Nur ASCII, C# 5 (Windows PowerShell 5.1).
using System;
using System.Collections.Generic;
using System.Linq;

public class Aktie {
    public string Sym; public string[] D; public double[] O, H, L, C, F; // F = Dividendenfaktor
    public double[] Sma10, Sma200, Rsi; public int[] PivH, PivL;
    public int N { get { return C.Length; } }

    public static Aktie Laden(string sym, long[] ts, double[] o, double[] h, double[] l, double[] c, double[] a, int shift, string bis) {
        var d = new List<string>(); var O = new List<double>(); var H = new List<double>(); var L = new List<double>(); var C = new List<double>(); var F = new List<double>();
        for (int i = 0; i < ts.Length; i++) {
            if (o[i] <= 0 || h[i] <= 0 || l[i] <= 0 || c[i] <= 0 || a[i] <= 0) continue;
            string t = new DateTime(1970, 1, 1).AddSeconds(ts[i] + shift).ToString("yyyy-MM-dd");
            if (string.CompareOrdinal(t, bis) > 0) continue;
            if (d.Count > 0 && d[d.Count - 1] == t) continue;
            d.Add(t); O.Add(o[i]); H.Add(h[i]); L.Add(l[i]); C.Add(c[i]); F.Add(a[i] / c[i]);
        }
        var x = new Aktie { Sym = sym, D = d.ToArray(), O = O.ToArray(), H = H.ToArray(), L = L.ToArray(), C = C.ToArray(), F = F.ToArray() };
        x.Indikatoren(); return x;
    }

    void Indikatoren() {
        int n = N; Sma10 = Sma(10); Sma200 = Sma(200); Rsi = new double[n];
        double g = 0, v = 0;
        for (int i = 1; i < n; i++) {
            double d = C[i] - C[i - 1], u = Math.Max(d, 0), w = Math.Max(-d, 0);
            if (i <= 14) { g += u / 14; v += w / 14; } else { g = (g * 13 + u) / 14; v = (v * 13 + w) / 14; }
            Rsi[i] = i < 14 ? 50 : (v == 0 ? 100 : 100 - 100 / (1 + g / v));
        }
        var ph = new List<int>(); var pl = new List<int>();
        for (int i = 10; i < n - 10; i++) {
            bool hi = true, lo = true;
            for (int k = i - 10; k <= i + 10; k++) { if (H[k] > H[i] || (H[k] == H[i] && k < i)) hi = false; if (L[k] < L[i] || (L[k] == L[i] && k < i)) lo = false; }
            if (hi) ph.Add(i); if (lo) pl.Add(i);
        }
        PivH = ph.ToArray(); PivL = pl.ToArray();
    }
    double[] Sma(int m) { var r = new double[N]; double s = 0; for (int i = 0; i < N; i++) { s += C[i]; if (i >= m) s -= C[i - m]; r[i] = i >= m - 1 ? s / m : double.NaN; } return r; }
}

public class Lage {
    public bool Trend, Abstand, HoeheresTief, Boden, Unterstuetzung, RsiTief, Dreht;
    public double Kurs, Hoch, VomHoch, Tief, Rsi, RsiMin, Stop, ZielKlein, ZielGross; public int Beruehrungen, TageSeitTief; public bool Gueltig;
    public int Punkte { get { return (Trend ? 1 : 0) + (Abstand ? 1 : 0) + (HoeheresTief ? 1 : 0) + (Boden ? 1 : 0) + (Unterstuetzung ? 1 : 0) + (RsiTief ? 1 : 0) + (Dreht ? 1 : 0); } }
    public bool Alle { get { return Gueltig && Punkte == 7; } }
}

public class Ergebnis {
    public string Name; public double Ende, ProJahr, Rueckgang, Treffer, SchnittTage, SchnittGewinn, SchnittVerlust, Haelfte1, Haelfte2, Investiert; public int Trades, Signale; public double[] Kurve; public List<string> Liste = new List<string>();
}

public static class Strategie {
    // Bewertet Tag i nur mit Daten bis einschliesslich Tag i.
    public static Lage Pruefe(Aktie a, int i) {
        var r = new Lage(); if (i < 504) return r; r.Gueltig = true;
        double c = a.C[i]; r.Kurs = c;
        int hi = i, lo = i;
        for (int k = i - 251; k <= i; k++) if (a.H[k] > a.H[hi]) hi = k;
        for (int k = i - 59; k <= i; k++) if (a.L[k] < a.L[lo]) lo = k;
        r.Hoch = a.H[hi]; r.VomHoch = c / r.Hoch - 1; r.Tief = a.L[lo]; r.TageSeitTief = i - lo;
        // 1 Langfristiger Aufwaertstrend: hoeher als vor 2 Jahren
        r.Trend = c > a.C[i - 504];
        // 2 Nicht am Hoch: mind. 10 % darunter, Hoch mind. 30 Handelstage her
        r.Abstand = r.VomHoch <= -0.10 && i - hi >= 30;
        // 3 Hoeheres Tief: juengstes Tief ueber dem tiefsten Tief davor (vor 6 bis 24 Monaten)
        double alt = double.MaxValue; for (int k = i - 504; k <= i - 120; k++) alt = Math.Min(alt, a.L[k]);
        r.HoeheresTief = r.Tief > alt;
        // 4 Boden: Tief haelt seit mind. 10 Handelstagen, Kurs noch hoechstens 12 % darueber
        r.Boden = r.TageSeitTief >= 10 && c <= r.Tief * 1.12;
        // 5 Unterstuetzung: mind. 2 fruehere Wendepunkte (3 Jahre) hoechstens 4 % vom Tief entfernt
        int n = 0;
        foreach (int k in a.PivL) if (k >= i - 756 && k <= i - 70 && Math.Abs(a.L[k] / r.Tief - 1) <= 0.04) n++;
        foreach (int k in a.PivH) if (k >= i - 756 && k <= i - 70 && Math.Abs(a.H[k] / r.Tief - 1) <= 0.04) n++;
        r.Beruehrungen = n; r.Unterstuetzung = n >= 2;
        // 6 RSI: in den letzten 20 Tagen unter 40, heute noch untere Haelfte
        double m = 100; for (int k = i - 19; k <= i; k++) m = Math.Min(m, a.Rsi[k]);
        r.Rsi = a.Rsi[i]; r.RsiMin = m; r.RsiTief = m < 40 && r.Rsi < 50;
        // 7 Dreht nach oben: ueber 10-Tage-Schnitt und hoeher als vor 5 Tagen
        r.Dreht = c > a.Sma10[i] && c > a.C[i - 5];
        // Marken: Boden gebrochen, naechster Widerstand, neues Hoch
        r.Stop = r.Tief * 0.97; r.ZielGross = r.Hoch * 1.01;
        double w = double.MaxValue;
        foreach (int k in a.PivH) if (k >= i - 504 && k <= i - 10 && a.H[k] >= c * 1.08) w = Math.Min(w, a.H[k]);
        r.ZielKlein = w < double.MaxValue ? w * 0.99 : r.ZielGross;
        return r;
    }

    class Pos { public int A, T0, K0; public double Stueck, Einsatz, Stop, Ziel; public bool Raus; }

    // daten = Handelstage, fx = USD je EUR
    public class Test {
        public Aktie[] A; public string[] T; public double[] Fx; public Lage[][] G; public int[][] Ix; public int T0;
        public double Kapital = 1500, Gebuehr = 1, Spread = 0.0005; public int Plaetze = 5, MaxTage = 504;

        public Test(Aktie[] a, Aktie etf, Aktie eurusd, string start) {
            A = a; T = etf.D; Fx = new double[T.Length]; int j = 0; double f = eurusd.C[0];
            for (int t = 0; t < T.Length; t++) { while (j < eurusd.N && string.CompareOrdinal(eurusd.D[j], T[t]) <= 0) f = eurusd.C[j++]; Fx[t] = f; }
            T0 = Array.FindIndex(T, x => string.CompareOrdinal(x, start) >= 0);
            Ix = a.Select(x => { var m = new Dictionary<string, int>(); for (int k = 0; k < x.N; k++) m[x.D[k]] = k; return T.Select(d => m.ContainsKey(d) ? m[d] : -1).ToArray(); }).ToArray();
            G = a.Select((x, q) => { var g = new Lage[T.Length]; for (int t = T0 - 1; t < T.Length; t++) if (Ix[q][t] >= 0) g[t] = Pruefe(x, Ix[q][t]); return g; }).ToArray();
        }

        public int Signaltage() { return G.Sum(g => g.Count(x => x != null && x.Alle)); }
        public int Pruefungen() { return G.Sum(g => g.Count(x => x != null && x.Gueltig)); }

        public Ergebnis Lauf(string name, bool gross, Random zufall, double p) {
            double bar = Kapital, wert = Kapital, investiert = 0; var pos = new List<Pos>(); var r = new Ergebnis { Name = name }; var kurve = new List<double>();
            var letzter = new double[A.Length]; int sieg = 0; double tage = 0, sg = 0, sv = 0;
            for (int t = T0; t < T.Length; t++) {
                // Ausstieg zur Eroeffnung, wenn der Boden am Vortag per Schlusskurs gebrochen war
                for (int z = pos.Count - 1; z >= 0; z--) {
                    var q = pos[z]; int k = Ix[q.A][t]; if (k < 0 || !q.Raus) continue;
                    Zu(q, A[q.A].O[k], k, t, "Boden gebrochen", ref bar, r, ref sieg, ref tage, ref sg, ref sv); pos.RemoveAt(z);
                }
                var kand = new List<int>();
                for (int q = 0; q < A.Length; q++) { var g = G[q][t - 1]; if (g == null || !g.Gueltig || Ix[q][t] < 0) continue; if (zufall == null ? g.Alle : zufall.NextDouble() < p) kand.Add(q); }
                foreach (int q in zufall == null ? kand.OrderBy(x => G[x][t - 1].Rsi).ToList() : kand.OrderBy(x => zufall.Next()).ToList()) {
                    if (pos.Count >= Plaetze) break; if (pos.Any(x => x.A == q)) continue;
                    var g = G[q][t - 1]; int k = Ix[q][t]; double o = A[q].O[k], ziel = gross ? g.ZielGross : g.ZielKlein;
                    if (o <= g.Stop || o >= ziel) continue;
                    double e = Math.Min(wert / Plaetze, bar); if (e < 50) break;
                    double st = (e - Gebuehr) * Fx[t] / (o * (1 + Spread) * A[q].F[k]);
                    bar -= e; pos.Add(new Pos { A = q, T0 = t, K0 = k, Stueck = st, Einsatz = e, Stop = g.Stop, Ziel = ziel });
                }
                for (int z = pos.Count - 1; z >= 0; z--) {
                    var q = pos[z]; int k = Ix[q.A][t]; if (k < 0) continue; var a = A[q.A];
                    if (a.H[k] >= q.Ziel) { Zu(q, Math.Max(q.Ziel, a.O[k]), k, t, "Ziel erreicht", ref bar, r, ref sieg, ref tage, ref sg, ref sv); pos.RemoveAt(z); continue; }
                    if (t - q.T0 >= MaxTage) { Zu(q, a.C[k], k, t, "2 Jahre vorbei", ref bar, r, ref sieg, ref tage, ref sg, ref sv); pos.RemoveAt(z); continue; }
                    if (a.C[k] < q.Stop) q.Raus = true;
                }
                double inv = 0;
                foreach (var q in pos) { int k = Ix[q.A][t]; if (k >= 0) letzter[q.A] = A[q.A].C[k] * A[q.A].F[k]; inv += q.Stueck * letzter[q.A] / Fx[t]; }
                wert = bar + inv; investiert += inv / wert; kurve.Add(wert);
            }
            r.Trades = r.Liste.Count; r.Treffer = r.Trades > 0 ? (double)sieg / r.Trades : 0; r.SchnittTage = r.Trades > 0 ? tage / r.Trades : 0;
            r.SchnittGewinn = sieg > 0 ? sg / sieg : 0; r.SchnittVerlust = r.Trades > sieg ? sv / (r.Trades - sieg) : 0; r.Investiert = investiert / kurve.Count;
            Kennzahlen(r, kurve); return r;
        }
        void Zu(Pos q, double kurs, int k, int t, string grund, ref double bar, Ergebnis r, ref int sieg, ref double tage, ref double sg, ref double sv) {
            double e = q.Stueck * kurs * (1 - Spread) * A[q.A].F[k] / Fx[t] - Gebuehr, g = e / q.Einsatz - 1; bar += e; tage += t - q.T0; if (g > 0) { sieg++; sg += g; } else sv += g;
            r.Liste.Add(A[q.A].Sym + "|" + T[q.T0] + "|" + T[t] + "|" + g.ToString("0.000", System.Globalization.CultureInfo.InvariantCulture) + "|" + grund);
        }
        void Kennzahlen(Ergebnis r, List<double> k) {
            double h = Kapital; foreach (double v in k) { h = Math.Max(h, v); r.Rueckgang = Math.Min(r.Rueckgang, v / h - 1); }
            double j = (DateTime.Parse(T[T.Length - 1]) - DateTime.Parse(T[T0])).TotalDays / 365.25; r.Ende = k[k.Count - 1]; r.ProJahr = Math.Pow(r.Ende / Kapital, 1 / j) - 1;
            r.Haelfte1 = k[k.Count / 2] / Kapital - 1; r.Haelfte2 = r.Ende / k[k.Count / 2] - 1; r.Kurve = k.ToArray();
        }
        public Ergebnis Halten(string name, Aktie etf) {
            var k = new List<double>(); for (int t = T0; t < T.Length; t++) k.Add(Kapital * (etf.C[t] * etf.F[t] / Fx[t]) / (etf.O[T0] * etf.F[T0] / Fx[T0])); var r = new Ergebnis { Name = name, Investiert = 1 }; Kennzahlen(r, k); return r;
        }
        // Alle Aktien der Liste gleich gewichtet, ohne Auswahl und Timing
        public Ergebnis AlleHalten(string name) {
            var k = new List<double>(); double w = Kapital;
            for (int t = T0; t < T.Length; t++) {
                double s = 0; int n = 0; for (int q = 0; q < A.Length; q++) { int x = Ix[q][t], y = Ix[q][t - 1]; if (x < 505 || y < 0) continue; s += A[q].C[x] * A[q].F[x] / (A[q].C[y] * A[q].F[y]); n++; }
                if (n > 0) w *= s / n * Fx[t - 1] / Fx[t]; k.Add(w);
            }
            var r = new Ergebnis { Name = name, Investiert = 1 }; Kennzahlen(r, k); return r;
        }
        public double[] Zufall(bool gross, int laeufe) {
            double p = (double)Signaltage() / Pruefungen(); var r = new double[laeufe]; System.Threading.Tasks.Parallel.For(0, laeufe, new System.Threading.Tasks.ParallelOptions { MaxDegreeOfParallelism = Math.Max(1, Environment.ProcessorCount / 2) }, i => { r[i] = Lauf("", gross, new Random(1000 + i), p).ProJahr; }); Array.Sort(r); return r;
        }
    }
}
