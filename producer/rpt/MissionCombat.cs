using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Collections.Generic;
namespace Bellum {
public sealed partial class MissionExporter {
    // Only thrown-projectile paths are held. Ordinary bullet trajectories stream past.
    sealed class Grenade {public int Id,Birth;public string Key,Ammo="";public readonly List<object> Points=new List<object>();}
    readonly Dictionary<string,Grenade> grenades=new Dictionary<string,Grenade>();
    readonly Dictionary<int,Tuple<string,int[]>> grenadeRefs=new Dictionary<int,Tuple<string,int[]>>();
    readonly Dictionary<string,string> ammoTypes=new Dictionary<string,string>();
    readonly Dictionary<string,int> ammoHits=new Dictionary<string,int>();
    long combatEffects,grenadePaths;
    int pendingGrenadePoints;
    bool referenceWarning;
    static string Shot(int id,int shot,int birth){return id+":"+shot+":"+birth;}
    static object[] Decimetres(object[] r,int at){return r.Skip(at).Take(3).Select(v=>(object)(Num(v)/10)).ToArray();}
    void Point(Grenade g,int t,object[] pos){
        if(t<g.Birth||t-g.Birth>600000)throw new FormatException("Grenade trajectory outside ten-minute limit");
        if(g.Points.Count>=6000||pendingGrenadePoints>=100000)throw new FormatException("Grenade path memory limit exceeded (6,000 per flight / 100,000 pending samples)");
        g.Points.Add(new object[]{t,pos});
        pendingGrenadePoints++;
    }
    void FinishGrenade(string key,int end){
        Grenade g;if(!grenades.TryGetValue(key,out g))return;
        grenades.Remove(key);
        pendingGrenadePoints-=g.Points.Count;
        foreach(int reference in grenadeRefs.Where(x=>x.Value.Item1==key).Select(x=>x.Key).ToArray())grenadeRefs.Remove(reference);
        if(g.Points.Count==0)return;
        var points=g.Points.Cast<object[]>().OrderBy(x=>Int(x[0])).Cast<object>().ToArray();
        end=Math.Max(end,Int(((object[])points[points.Length-1])[0]));
        // Duplicate the complete bounded trajectory in every intersected checkpoint.
        // A seek into a flight never depends on replaying its earlier launch.
        for(int chunk=g.Birth/Interval;chunk<=end/Interval;chunk++)
            Emit(new object[]{"f",Math.Max(g.Birth,chunk*Interval),g.Id,"path",g.Key,g.Ammo,points,g.Birth,end});
        grenadePaths++;
    }
    sealed class Flight {
        public int Time;
        public object[] Position;
        public string Ammo="";
        // The engine's impact severity, -1 when the capture predates it.
        public int Hit=-1;
    }
    readonly Dictionary<string,Flight> flights=new Dictionary<string,Flight>();
    readonly HashSet<string> unknownBlasts=new HashSet<string>();
    readonly Dictionary<string,string> launchMagazines=new Dictionary<string,string>();
    readonly Dictionary<int,string> heldWeapons=new Dictionary<int,string>();
    readonly Dictionary<int,Dictionary<string,string>> loadedMagazines=new Dictionary<int,Dictionary<string,string>>();
    void RememberEquipment(int reference,int kind,object[] state){
        if(kind==0 && state.Length>13 && Object.Equals(state[12],state[13]))heldWeapons[reference]=state[12] as string;
        if(kind!=1 || loadedMagazines.ContainsKey(reference))return;
        var map=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        foreach(object slot in state.Take(3)){
            var gear=slot as object[];
            if(gear==null||gear.Length<5||!(gear[0] is string))continue;
            var mag=gear[4] as object[];
            if(mag!=null && mag.Length>0 && mag[0] is string)map[(string)gear[0]]=(string)mag[0];
        }
        loadedMagazines[reference]=map;
    }
    void ResolveLegacyEffect(Dictionary<int,Actor> actors,object[] row){
        if(Str(row[0])!="f")return;
        string key=Str(row[4]);
        if(!unknownBlasts.Contains(key))return;
        string mag;
        if((Str(row[3])=="shot"||Str(row[3])=="turretShot") && row.Length>=12 && !String.IsNullOrEmpty(Str(row[10]))){
            launchMagazines[key]=Str(row[10]);
        }else if(Str(row[3])=="shot"){
            Actor actor;string weapon;Dictionary<string,string> mags;
            if(actors.TryGetValue(Int(row[2]),out actor) && heldWeapons.TryGetValue(actor.Refs[0],out weapon) &&
                !String.IsNullOrEmpty(weapon) && loadedMagazines.TryGetValue(actor.Refs[1],out mags) && mags.TryGetValue(weapon,out mag))
                launchMagazines[key]=mag;
        }else if(Str(row[3])=="blast" && launchMagazines.TryGetValue(key,out mag)){
            row[6]="mag:"+mag; launchMagazines.Remove(key);
        }
    }
    readonly Queue<string> launchOrder=new Queue<string>();
    void Launch(string key,int time,object[] position){
        while(launchOrder.Count>=65536) flights.Remove(launchOrder.Dequeue());
        launchOrder.Enqueue(key);
        flights[key]=new Flight{Time=time,Position=position};
    }
    void Segment(string key,int owner,int time,object[] position){
        Flight flight;
        if(!flights.TryGetValue(key,out flight)||time<flight.Time)return;
        int start=flight.Time;
        if(time>start && time-start<=10000 && !position.SequenceEqual(flight.Position)){
            // Each checkpoint can reconstruct the last 180 ms of visible trail independently.
            for(int i=start/Interval;i<=(time+180)/Interval;i++)
                Emit(new object[]{"f",Math.Max(start,i*Interval),owner,"flight",key,start,time,flight.Position,position});
        }
        flight.Time=time;flight.Position=position;
    }
    readonly Dictionary<string,string> surfaces=new Dictionary<string,string>();
    void Contact(string key,int owner,int time,object[] pos,int flag,int hit){
        if(flag!=1 && flag<32)return;
        string surface="";
        if(flag>=32)surfaces.TryGetValue(Shot(owner,(flag-32)%256,(flag-32)/256),out surface);
        Flight flight;bool tracked=flights.TryGetValue(key,out flight);
        string ammo=tracked?flight.Ammo:"";
        // A per-impact value wins. A capture without it falls back to the class
        // value, and a capture that predates both writes the eight-field row.
        int severity=hit>=0?hit:(tracked?flight.Hit:-1);
        if(severity>=0)Emit(new object[]{"f",time,owner,"impact",key,pos,ammo,surface??"",severity});
        else Emit(new object[]{"f",time,owner,"impact",key,pos,ammo,surface??""});
        combatEffects++;
    }
    readonly Dictionary<string,object[]> pendingTurretShots=new Dictionary<string,object[]>();
    void QueueShot(object[] row){
        if(Str(row[3])!="turretShot"){Emit(row);return;}
        if(pendingTurretShots.Count>=1024)FlushTurretShots();
        string key=Str(row[4]);object[] previous;
        if(pendingTurretShots.TryGetValue(key,out previous))Emit(previous);
        pendingTurretShots[key]=row;
    }
    void FlushTurretShots(){
        foreach(var row in pendingTurretShots.Values)Emit(row);
        pendingTurretShots.Clear();
    }
    void Combat(object[] r){
        string tag=Str(r[0]);
        if(tag=="gt"){
            if(r.Length!=7 && r.Length!=8)throw new FormatException("Invalid grenade type");
            if(Int(r[5])==2){
                var chars=Arr(r[6]);
                if(chars.Length>1 && chars.Length<=128 && Int(chars[0])==64 && Int(r[3])>=0 && Int(r[3])<256){
                    var value=new string(chars.Skip(1).Select(x=>(char)Int(x)).ToArray());
                    surfaces[Shot(Id(r[2]),Int(r[3]),Int(r[4]))]=value;
                }
            }
            if(Int(r[5])==0){string key=Shot(Id(r[2]),Int(r[3]),Time(r[4]));var chars=Arr(r[6]);if(chars.Length>512)throw new FormatException("Grenade class too long");
                var text=new StringBuilder();foreach(var c in chars)text.Append(Char.ConvertFromUtf32(Int(c)));
                if(ammoTypes.Count>4096){ammoTypes.Clear();ammoHits.Clear();}ammoTypes[key]=text.ToString();
                // A capture made before the severity field carries seven fields; -1 stands for absent.
                if(r.Length==8)ammoHits[key]=Int(r[7]);}
            return;
        }
        if(tag=="q"){
            if(r.Length<6)throw new FormatException("Invalid shot classification");
            string shotKey=Shot(Id(r[2]),Int(r[3]),Time(r[5]));
            object[] turretShot;string ammoName;
            if(pendingTurretShots.TryGetValue(shotKey,out turretShot)){
                pendingTurretShots.Remove(shotKey);
                string typeRef=r.Length>=8?Shot(Id(r[2]),Int(r[6]),Time(r[7])):shotKey;
                Emit(ammoTypes.TryGetValue(typeRef,out ammoName)?turretShot.Concat(new object[]{ammoName}).ToArray():turretShot);
            }
            if(Int(r[4])!=1){
                string bulletKey=Shot(Id(r[2]),Int(r[3]),Time(r[5]));
                Flight flight;string roundClass;
                string bulletType=Shot(Id(r[2]),Int(r[6]),Time(r[7]));
                if(r.Length>=8 && flights.TryGetValue(bulletKey,out flight) && ammoTypes.TryGetValue(bulletType,out roundClass)){
                    flight.Ammo=roundClass;
                    int bulletHit;if(ammoHits.TryGetValue(bulletType,out bulletHit))flight.Hit=bulletHit;
                }
                return;
            }
            int id=Id(r[2]),birth=Time(r[5]);string key=Shot(id,Int(r[3]),birth);
            flights.Remove(key);
            if(grenades.Count>=4096)throw new FormatException("More than 4096 simultaneous grenade tracks");
            string typeKey=r.Length>=8?Shot(id,Int(r[6]),Time(r[7])):key,ammo;
            var g=new Grenade{Id=id,Birth=birth,Key=key};if(ammoTypes.TryGetValue(typeKey,out ammo))g.Ammo=ammo;
            grenades[key]=g;Emit(new object[]{"f",birth,id,"throw",key});return;
        }
        if(tag=="pr"){
            if(r.Length!=5)throw new FormatException("Invalid projectile reference");
            int reference=Id(r[1]),birth=Time(r[4]);string key=Shot(Id(r[2]),Int(r[3]),birth);
            if(grenadeRefs.Count>=65536){
                grenadeRefs.Remove(grenadeRefs.Keys.First());
                if(!referenceWarning){warnings.Add("Projectile decoder reached 65,536 live references; oldest unresolved paths were discarded.");referenceWarning=true;}
            }
            grenadeRefs[reference]=Tuple.Create(key,new[]{birth,0,0,0});
            return;
        }
        if(tag=="pt"){
            if(r.Length!=7)throw new FormatException("Invalid projectile point");
            Tuple<string,int[]> state;if(!grenadeRefs.TryGetValue(Id(r[1]),out state)){unsupportedProjectiles++;return;}
            for(int i=0;i<4;i++)state.Item2[i]=checked(state.Item2[i]+Int(r[i+2]));
            int t=Time(state.Item2[0]);var pos=state.Item2.Skip(1).Select(v=>(object)(v/10.0)).ToArray();
            if(Int(r[6])!=3)Segment(state.Item1,Int32.Parse(state.Item1.Split(':')[0]),t,pos);
            Grenade g;if(grenades.TryGetValue(state.Item1,out g))Point(g,t,pos);
            else Contact(state.Item1,Int32.Parse(state.Item1.Split(':')[0]),t,pos,Int(r[6]),-1);
            if(Int(r[6])==3)grenadeRefs.Remove(Id(r[1]));
            return;
        }
        if(tag=="s"){
            if(r.Length<10)throw new FormatException("Invalid firing event");
            Launch(Shot(Id(r[2]),Int(r[3]),Time(r[1])),Time(r[1]),Decimetres(r,4));
            if(r.Length>10){
                int size=Int(r[10]);
                if(size==-1||size==-2){
                    if(r.Length>251)throw new FormatException("Oversized shot identity");
                    var chars89=new System.Text.StringBuilder();
                    for(int j=11;j<r.Length;j++){
                        int v=Int(r[j]),a=v/128,b=v%128;
                        if(a<32||a>126||(b<32&&!(b==0&&j==r.Length-1))||b>126)throw new FormatException("Invalid packed shot identity");
                        chars89.Append((char)a);if(b!=0)chars89.Append((char)b);
                    }
                    var fields=chars89.ToString().Split('|');
                    if(fields.Length!=5)throw new FormatException("Invalid shot identity");
                    int stamp89=Time(r[1]),owner89=Id(r[2]);
                    QueueShot(new object[]{"f",stamp89,owner89,size==-2?"turretShot":"shot",Shot(owner89,Int(r[3]),stamp89),Decimetres(r,4),Decimetres(r,7),fields[0],fields[2],fields[1]==""?fields[0]:fields[1],fields[3],fields[4]=="1"});
                    combatEffects++;return;
                }
                if(size<1||size>72||r.Length<11+size||r.Length>11+size+48)throw new FormatException("Invalid turret weapon");
                var chars=r.Skip(11).Select(x=>Int(x)).ToArray();
                if(chars.Any(x=>x<32||x>126))throw new FormatException("Invalid turret weapon characters");
                var label=new string(chars.Select(x=>(char)x).ToArray());
                int stamp=Time(r[1]),owner=Id(r[2]);
                QueueShot(new object[]{"f",stamp,owner,"turretShot",Shot(owner,Int(r[3]),stamp),Decimetres(r,4),Decimetres(r,7),label.Substring(0,size),label.Substring(size)});
                combatEffects++;return;
            }
            int t=Time(r[1]),id=Id(r[2]);object[] def;
            bool vehicle=definitions.TryGetValue(id,out def) && Int(def[5])!=0;
            Emit(vehicle ? new object[]{"f",t,id,"shot",Shot(id,Int(r[3]),t),Decimetres(r,4),Decimetres(r,7)} :
                new object[]{"f",t,id,"shot",Shot(id,Int(r[3]),t),Decimetres(r,4)});combatEffects++;return;
        }
        if(tag=="b"||tag=="x"||tag=="e"){
            if(r.Length!=9 && r.Length!=10)throw new FormatException("Invalid projectile event");
            int t=Time(r[1]),id=Id(r[2]);string key=Shot(id,Int(r[3]),Time(r[7]));Grenade g;
            Flight flight; flights.TryGetValue(key,out flight);
            if(tag=="x" || (tag=="b" && Int(r[8])!=3) || (tag=="e" && flight!=null && flight.Ammo!=""))Segment(key,id,t,Decimetres(r,4));
            if(tag=="x"||tag=="e")flights.Remove(key);
            if(grenades.TryGetValue(key,out g)){
                Point(g,t,Decimetres(r,4));
                if(tag=="x" && (g.Ammo??"").IndexOf("chemlight",StringComparison.OrdinalIgnoreCase)<0){Emit(new object[]{"f",t,id,"blast",key,Decimetres(r,4),g.Ammo});combatEffects++;}
                if(tag=="x"||tag=="e")FinishGrenade(key,t);
            }else if(tag=="x") {if(flight==null||flight.Ammo=="")unknownBlasts.Add(key); Emit(new object[]{"f",t,id,"blast",key,Decimetres(r,4),flight==null?"":flight.Ammo});combatEffects++;}
            else if(tag=="b")Contact(key,id,t,Decimetres(r,4),Int(r[8]),r.Length>=10?Int(r[9]):-1);
            return;
        }
    }
    void FinishCombat(){FlushTurretShots();foreach(var key in grenades.Keys.ToArray()){
        var g=grenades[key];int last=g.Points.Count==0?g.Birth:Int(((object[])g.Points.Last())[0]);FinishGrenade(key,last);
    }}
}
}


