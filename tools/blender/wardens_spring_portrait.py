"""Frontal crowned portrait for the round Astral Font, in sculpt-local coordinates."""
from math import cos, exp, pi, sin, sqrt, tau

from mathutils import Vector


# Height from chin, cheek half-width, skull depth, fore/aft center.
SECTION = [
    (0.00,.17,.28,-.25), (.09,.30,.42,-.19), (.23,.46,.55,-.12),
    (.45,.61,.66,-.055), (.70,.75,.73,.005), (.93,.83,.78,.025),
    (1.18,.86,.81,.055), (1.50,.88,.84,.075), (1.78,.86,.84,.085),
    (2.05,.73,.74,.10), (2.24,.50,.52,.11), (2.39,.12,.14,.11),
]
CHIN = Vector((.12,-.10,13.17))
SCALE = 1.06


def placed(x,y,z):
    # A small nod softens the resting face and keeps the crown nearly upright.
    yp=y*cos(.038)-z*sin(.038)
    zp=y*sin(.038)+z*cos(.038)
    return CHIN+SCALE*Vector((x*cos(-.055)-yp*sin(-.055),
                              x*sin(-.055)+yp*cos(-.055),zp))


def profile(z):
    from wardens_spring_statue import interpolate
    return interpolate(SECTION,z)


def face_surface(x,z):
    width,depth,center=profile(z)
    front=sqrt(max(0,1-(x/width)**2))
    def mound(xc,zc,sx,sz):
        return exp(-((x-xc)/sx)**2-((z-zc)/sz)**2)
    side=-1 if x<0 else 1
    bridge=.32*mound(0,1.01,.122,.395)
    tip=.205*mound(0,.752,.161,.105)
    ala=.126*mound(side*.143,.732,.101,.068)
    cheek=.118*mound(side*.49,.875,.245,.22)
    brow=.15*mound(side*.36,1.33,.285,.13)
    socket=-.103*mound(side*.36,1.157,.24,.105)
    muzzle=.085*mound(0,.44,.335,.15)
    chin=.12*mound(0,.17,.24,.11)
    return center-depth*front-front*(bridge+tip+ala+cheek+brow+socket+muzzle+chin)


def skull(stone,skin):
    from wardens_spring_statue import sweep
    sweep(stone,skin,[(.16,.035,12.02,.58,.48),(.16,.045,12.30,.51,.46),
                      (.15,.055,12.66,.42,.43),(.13,.045,13.05,.39,.44),
                      (.12,.055,13.42,.46,.47),(.13,.065,13.66,.50,.50)],sides=20)
    rows=[]
    for j in range(34):
        z=2.39*j/33
        width,depth,center=profile(z)
        row=[]
        for i in range(56):
            a=tau*i/56
            x=width*sin(a)
            y=face_surface(x,z) if cos(a)>0 else center-depth*cos(a)
            row.append(placed(x,y,z))
        rows.append(row)
    stone.loft(rows,skin)


def resting_eyes(detail,skin,eyeshadow,brow_tone):
    from wardens_spring_statue import sweep
    for side in (-1,1):
        # A closed eyelid has no exposed iris or sclera. The upper lid is a
        # full convex patch whose lower edge meets the darker incision.
        rows=[]; lash=[]; lid_fold=[]; under=[]; eyebrow=[]
        for i in range(21):
            t=i/20
            h=max(0,sin(pi*t))
            x=side*(.125+.505*t)
            seam=1.15-.043*h+.020*t
            top=seam+.129*h**.76
            row=[]
            for j in range(8):
                v=j/7
                z=seam+(top-seam)*v
                relief=.008+h*(.025*(1-v)+.055*sin(pi*v)**.8)
                row.append(placed(x,face_surface(x,z)-relief,z))
            rows.append(row)
            lash.append((x,face_surface(x,seam)-.012-.028*h,seam,.006+.015*h,.008))
            lid_fold.append((x,face_surface(x,top)-.008,top,.003+.006*h,.005))
            lower=seam-.045*h
            under.append((x,face_surface(x,lower)-.008,lower,.006+.013*h,.010))
            z=1.331+.059*h-.036*t
            w=.007+.033*(1-t)**.5*(.45+.55*h**.55)
            eyebrow.append((x,face_surface(x,z)-.022,z,w,.02))
        detail.loft(rows,skin,closed=False,caps=False)
        sweep(detail,brow_tone,lash,sides=7,between=1,transform=placed)
        sweep(detail,eyeshadow,lid_fold,sides=6,between=1,transform=placed)
        sweep(detail,skin,under,sides=6,between=1,transform=placed)
        sweep(detail,eyeshadow,eyebrow,sides=7,between=1,transform=placed)


def lips_and_ears(detail,skin,lip_tone,crease):
    from wardens_spring_statue import sweep,ellipsoid
    for upper in (False,True):
        rows=[]
        for i in range(23):
            u=(i-11)/11;x=u*.289;e=1-u*u
            seam=.451-.052*abs(u)**1.5-.013*exp(-((abs(u)-.45)/.23)**2)
            depth=.052+.017*exp(-((abs(u)-.31)/.22)**2) if upper else .077
            row=[]
            for j in range(7):
                v=j/6;z=seam+depth*e*v*(1 if upper else -1)
                y=face_surface(x,z)-.007-e*(.034*(1-v)+.051*sin(pi*v))
                row.append(placed(x,y,z))
            rows.append(row)
        detail.loft(rows,lip_tone if upper else skin,closed=False,caps=False)
    seam=[]
    for i in range(15):
        u=(i-7)/7;x=u*.291;e=1-u*u
        z=.451-.052*abs(u)**1.5-.013*exp(-((abs(u)-.45)/.23)**2)
        seam.append((x,face_surface(x,z)-.011-.038*e,z,.005+.011*e,.009))
    sweep(detail,crease,seam,sides=6,between=1,transform=placed)
    for s in (-1,1):
        x=s*.139;z=.703
        ellipsoid(detail,crease,(x,face_surface(x,z)-.009,z),(.062,.022,.020),placed,sides=10)
        ellipsoid(detail,skin,(s*.80,.018,.902),(.131,.176,.23),placed,sides=14)


def long_hair(hair,hair_base,hair_lit,hair_shade):
    from wardens_spring_statue import interpolate
    # Heart-shaped part: the small crescent below the band is high at the
    # center of the forehead, then sweeps down above each closed eyelid.
    rows=[]
    for j in range(16):
        t=j/15;row=[]
        for i in range(64):
            a=tau*i/64
            front=max(0,cos(a))
            bottom=.82+.96*front**2.30+.13*front**22
            z=bottom+(2.46-bottom)*t
            radius=sqrt(max(.001,1-((z-1.31)/1.16)**2))
            grain=.021*cos(12*a-2.25*t)*sin(pi*t)
            row.append(placed((.967+grain)*radius*sin(a),
                              .055-(.929+grain)*radius*cos(a),z))
        rows.append(row)
    hair.loft(rows,hair_lit)

    def lock(path,mat):
        controls=[(i,*point) for i,point in enumerate(path)]
        intervals=(len(path)-1)*2
        track=[interpolate(controls,j/2) for j in range(intervals+1)]
        rows=[]
        for j,(x,y,z,w,d) in enumerate(track):
            v=(Vector(track[min(j+1,intervals)][:3])-Vector(track[max(0,j-1)][:3])).normalized()
            side=v.cross(Vector((0,1,0))).normalized()
            normal=side.cross(v).normalized()
            p=Vector((x,y,z))
            row=[]
            for k in range(14):
                a=k*tau/14;u=cos(a)
                crest=.78+.23*cos(2.2*pi*u+.44*sin(pi*j/intervals))
                q=p+side*(u*w)+normal*(sin(a)*d*crest)
                # Tuck the actual hair surface underneath the metal at the
                # temple so the crown's lower rim reads all the way around.
                ease=max(0,min(1,(q.z-1.62)/.15))
                radius=sqrt(q.x*q.x+((q.y-.070)/.90)**2)
                if radius>.914 and ease:
                    scale=1+ease*(.914/radius-1)
                    q.x*=scale
                    q.y=.070+(q.y-.070)*scale
                row.append(placed(*q))
            rows.append(row)
        hair.loft(rows,mat)

    # Long overlapping hair descends behind both shoulders. The temples are
    # parted symmetrically and clear the eyes; no tied section or lateral fan.
    for s in (-1,1):
        for i in range(4):
            t=i/3
            path=[(s*(.09+.31*t),-.63+.62*t,2.14+.11*t,.12,.11),
                  (s*(.47+.095*t),-.72+.70*t,1.87+.11*t,.25,.16),
                  (s*(.75+.12*t),-.56+.80*t,1.59+.08*t,.25,.17),
                  (s*(.84+.16*t),-.36+.87*t,1.27+.03*t,.215,.165),
                  (s*(.87+.20*t),-.19+.93*t,.81+.01*t,.208,.17),
                  (s*(.93+.24*t),-.14+.96*t,.27-.05*t,.225,.17),
                  (s*(1.07+.24*t),-.08+.92*t,-.24-.11*t,.23,.16),
                  (s*(1.14+.22*t),-.01+.87*t,-.58-.16*t,.21,.15),
                  (s*(1.18+.23*t),.04+.85*t,-.84-.16*t,.14,.12),
                  (s*(1.19+.32*t),.09+.85*t,-1.17-.17*t,.025,.04)]
            lock(path,[hair_lit,hair_base,hair_lit,hair_shade][i])
        # Rear locks fall flush with the shoulder-blade curtain when seen from behind.
        for i in range(3):
            t=i/2
            path=[(s*(.14+.28*t),.43+.04*t,2.16,.16,.13),
                  (s*(.41+.20*t),.65+.10*t,1.80,.34,.23),
                  (s*(.42+.25*t),.73+.11*t,1.13,.36,.24),
                  (s*(.36+.32*t),.75+.12*t,.41,.35,.23),
                  (s*(.39+.40*t),.77+.11*t,-.26,.36,.23),
                  (s*(.46+.46*t),.72+.16*t,-.79-.12*t,.30,.20),
                  (s*(.52+.48*t),.66+.12*t,-1.07-.11*t,.095,.085)]
            lock(path,hair_base if i==1 else hair_lit)


def five_point_crown(trim,gold,gold_lit,gold_shadow):
    """An open five-point crown with a raised center ridge on each gold leaf."""
    # Heights alternate around the circlet by view depth so that from the
    # front the central point is tallest, side points flare outward and the
    # two rear leaves peek through the intermediate spaces.
    peaks=[3.60,2.97,2.50,2.50,2.97]
    valleys=[2.15,2.08,2.065,2.08,2.15]
    def surface(a,z,rad):
        return placed(rad*sin(a),.070-rad*.90*cos(a),z)
    # Hollow rolled lower circlet. The underside and the inner wall are visible
    # at elevated gameplay-camera angles.
    base=[]
    for z,r in [(1.78,.911),(1.78,1.00),(1.83,1.042),(1.91,1.055),(1.95,1.031),
                (1.97,.939),(1.91,.920),(1.78,.911)]:
        base.append([surface(tau*i/70,z,r) for i in range(70)])
    trim.loft(base,gold,caps=False)
    edge=[]
    for z,r in [(1.813,1.015),(1.833,1.049),(1.858,1.052),(1.865,1.039)]:
        edge.append([surface(tau*i/70,z,r) for i in range(70)])
    trim.loft(edge,gold_lit,caps=False)

    # Each point is a folded solid plate. Crisp facets give the points
    # alternating glints even with the broad ambient courtyard lighting.
    for i in range(5):
        mid=tau*i/5
        span=pi/5
        peak=peaks[i]
        # A leaf runs between two valleys and shares its lower seam at z=1.92.
        front=[]
        for j in range(9):
            u=(j-4)/4
            a=mid+u*span
            valley=valleys[i-1 if u<0 else i]
            h=valley+(peak-valley)*(1-abs(u))
            r=1.044 + .255*(h-1.92)+.055*(1-abs(u))
            front.append((a,h,r))
        # Broad highlighted folds, with a single ridge down each pointed leaf.
        for first,last,mat in ((0,4,gold),(4,8,gold_lit)):
            rows=[]
            for j in range(first,last+1):
                a,h,r=front[j]
                ridge=.075*(1-abs((j-4)/4))
                rows.append([surface(a,1.92,1.031),surface(a,2.035,1.066+ridge),
                             surface(a,h,r),surface(a,h-.016,r-.070),surface(a,1.92,.952)])
            trim.loft(rows,mat,caps=False)


def build_portrait(stone,hair,trim,ivory,locks,gold,shadow):
    from wardens_spring_statue import Carving,material
    features=Carving("Warden_CarvedFeatures")
    line=material("Astral • warm lid crease",(137,115,91),.69)
    brow=material("Astral • carved umber eyelid",(117,98,81),.70)
    lip=material("Astral • honed marble lip",(197,174,152),.65)
    lit_hair=material("Astral • warm ivory locks",(210,193,168),.65)
    dark_hair=material("Astral • shaded ivory locks",(168,145,121),.72)
    lit_gold=material("Astral • polished crown facet",(220,167,71),.33,.66)
    skull(stone,ivory)
    resting_eyes(features,ivory,line,brow)
    lips_and_ears(features,ivory,lip,line)
    long_hair(hair,locks,lit_hair,dark_hair)
    five_point_crown(trim,gold,lit_gold,shadow)
    return features
