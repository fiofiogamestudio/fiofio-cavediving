// Include after page35.h + view35.h, at global scope.
// VGP 1 stores eight-byte records, 8192 records per 64 KiB page.
// Call only when the original cell would be rebuilt. Keep the result
// *out* of select35 and the dirty calculation; those use 'wanted' alone.
// Inputs are sorted unique cluster IDs; output is the sorted union.
#pragma once
#include <algorithm>
#include <cmath>
#include <vector>

namespace VGeo35 {
inline std::vector<U> keep10(const std::vector<Cluster>& groups, const View& view,
                             const std::vector<U>& wanted, U cap) {
    if (wanted.empty() || !cap || !view.width || !view.height ||
        !(view.focus > 0.f) || !std::isfinite(view.focus)) return wanted;
    const float fx = view.front.x, fy = view.front.y, fz = view.front.z;
    const float len = std::sqrt(fx*fx + fy*fy + fz*fz);
    if (!(len > 1.e-6f) || !std::isfinite(len)) return wanted;
    const float nx=fx/len, ny=fy/len, nz=fz/len;
    const float w=float(view.width), h=float(view.height), F=view.focus;
    const float D=.5f*std::sqrt(w*w+h*h), den=std::sqrt(F*F+D*D);

    constexpr U pageRecords=8192;
    auto pageLo=[=](const Cluster& g){return g.offset/pageRecords;};
    auto pageHi=[=](const Cluster& g){return (g.offset+g.count-1u)/pageRecords;};
    // In valid libraries offsets are monotone, 1..192 records per cluster.
    // Walk the same ascending page sequence, including straddling clusters.
    std::vector<U> pages;
    U used=0;
    for (U id : wanted) {
        const auto& g=groups[id];
        if (!g.count || g.count>cap-used) return wanted;
        used+=g.count;
        for (U p=pageLo(g); p<=pageHi(g); ++p)
            if (pages.empty() || pages.back()!=p) pages.push_back(p);
    }
    U spare=(std::min)(cap-used,used/10u);
    if (!spare) return wanted;
    struct Candidate {float score; U id;};
    std::vector<Candidate> extra;
    auto ramp=[](float x){x=std::clamp(x,0.f,1.f);return x*x*(3.f-2.f*x);};
    std::size_t curr=0, p=0;
    for (std::size_t k=0; k<groups.size(); ++k) {
        const auto& g=groups[k];
        if (!g.count || g.count>spare) continue;
        while (curr<wanted.size() && wanted[curr]<k) ++curr;
        if (curr<wanted.size() && wanted[curr]==k) continue;
        const U lo=pageLo(g), hi=pageHi(g);
        while (p<pages.size() && pages[p]<lo) ++p;
        if (p==pages.size()) break;
        if (pages[p]!=lo || (hi!=lo && (p+1>=pages.size() || pages[p+1]!=hi))) continue;
        const float x=g.x-view.pos.x,y=g.y-view.pos.y,z=g.z-view.pos.z;
        const float axial=x*nx+y*ny+z*nz;
        const float d=std::sqrt(x*x+y*y+z*z);
        const float cosine=axial/(std::max)(.001f,d);
        if (!(cosine>=.465f) || axial+g.radius<=0.f) continue;
        const float lateral=std::sqrt((std::max)(0.f,d*d-axial*axial));
        const float outside=(lateral*F-axial*D)/den-g.radius;
        const float cover=1.f-ramp(outside/(.035f+.20f*d));
        const float range=(std::max)(0.f,d-g.radius);
        const float depth=(std::max)({.12f,axial-g.radius,.68f*range});
        const float central=ramp((cosine-.55f)/.40f);
        const float nearLight=1.f-ramp((range-.45f)/2.35f);
        const float score=F*g.error/depth*cover*(.86f+.18f*central+nearLight*(.28f+.36f*central));
        if (!(score>=.135f)) continue;
        float priority=score*(.38f+.62f*ramp((cosine-.5f)/.45f));
        extra.push_back({priority,U(k)});
    }
    std::sort(extra.begin(),extra.end(),[](const Candidate& a,const Candidate& b){
        return a.score==b.score ? a.id<b.id : a.score>b.score;
    });
    std::vector<U> all=wanted;
    for (const auto& item:extra) {
        U n=groups[item.id].count;
        if (n>spare) continue;
        all.push_back(item.id);
        spare-=n;
        if (!spare) break;
    }
    std::sort(all.begin(),all.end());
    return all;
}
} // namespace VGeo35
