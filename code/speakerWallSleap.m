function R = speakerWallSleap(A, outlineFile, varargin)
%SPEAKERWALLSLEAP  The earphone test of speakerWall on SLEAP positions:
%SLEAP finds animals right next to the earphone (no dark-object mask), so
%this checks whether the avoidance seen in the tracking-free analysis is
%real. Uses the outlines already drawn for that session by speakerWall.
%
%   A = sleapIndividuals(<h5 folder>, <videos>, <videos>, 'StartTime', '2019-08-02 11:20:00', ...
%                        'LinkBy', 'names', 'MaxJumpPx', 150, 'PxPerMm', PXMM, 'RestSpeedMm', REST_MM, 'Plot', false);
%   R = speakerWallSleap(A, 'G:\Tadpoles\3Tadpoles_perturbation\Results\20190802_11-20\speaker_outline.mat')
%
%   Per outline period and phase: animals near the earphone (0-'ZoneMm' and
%   'GapMm'-'ZoneMm' from its outline), expected share from the same
%   positions turned around the jar centre (keeps each animal's distance
%   from the wall), ratio; still animals near it. Positions every 'StepS'
%   seconds (default 1). A check figure shows the outline on the SLEAP
%   positions: the earphone should sit in the gap the animals leave.
%   Options: 'GapMm' 3, 'ZoneMm' 12, 'StepS' 1, 'MinMin' 10, 'Plot' true.
    p = inputParser;
    p.addParameter('GapMm', 3);
    p.addParameter('ZoneMm', 12);
    p.addParameter('StepS', 1);
    p.addParameter('MinMin', 10);
    p.addParameter('Plot', true);
    p.parse(varargin{:}); opt = p.Results;
    O = load(outlineFile); seg = O.seg;
    b = A.blocks(1);
    pxmm = A.pxPerMm; if ~isfinite(pxmm), error('speakerWallSleap:scale', 'A has no scale: run sleapIndividuals with ''PxPerMm''.'); end
    step = max(1, round(opt.StepS / median(diff(b.t))));
    idx = 1:step:numel(b.t);
    t = b.t(idx); t = t(:); X = b.X(idx, :); Y = b.Y(idx, :); ph = b.ph(idx); ph = ph(:);
    st = logical(b.rest(idx, :));                             % resting
    nA = size(X, 2);
    [cx, cy, Rw] = fitWall(X(:), Y(:));
    fprintf('SLEAP: %d animals, %.1f h, positions every %.1f s; wall centre (%.0f, %.0f), radius %.1f mm\n', ...
            nA, (t(end) - t(1)) / 3600, step * median(diff(b.t)), cx, cy, Rw / pxmm);
    segOf = arrayfun(@(x) max([1, find([seg.t] <= x, 1, 'last')]), t);
    rows = {};
    for k = 1:numel(seg)
        if seg(k).none || isempty(seg(k).poly), continue; end
        for q = [1 0]
            m = segOf == k & ph == q;
            if sum(m) * step * median(diff(b.t)) / 60 < opt.MinMin, continue; end
            x = X(m, :); y = Y(m, :); s = st(m, :);
            ok = isfinite(x) & isfinite(y);
            P = [x(ok), y(ok)]; S = s(ok);
            d = distPoly(P, seg(k).poly) / pxmm;
            near0 = d <= opt.ZoneMm; nearG = d >= opt.GapMm & d <= opt.ZoneMm;
            r = hypot(P(:, 1) - cx, P(:, 2) - cy); a = atan2(P(:, 2) - cy, P(:, 1) - cx);
            h0 = zeros(size(d)); hG = h0; n0 = h0; nG = h0;
            for th = (10:10:350) * pi / 180
                dd = distPoly([cx + r .* cos(a + th), cy + r .* sin(a + th)], seg(k).poly) / pxmm;
                in = dd > 0;                                  % not on the earphone itself
                h0 = h0 + (in & dd <= opt.ZoneMm); n0 = n0 + in;
                vis = dd >= opt.GapMm; hG = hG + (vis & dd <= opt.ZoneMm); nG = nG + vis;
            end
            e0 = 100 * mean(h0 ./ max(n0, 1)); eG = 100 * mean(hG ./ max(nG, 1));
            lbl = 'light'; if q == 0, lbl = 'dark'; end
            hrs = sum(m) * step * median(diff(b.t)) / 3600;
            rows(end + 1, :) = {k, seg(k).video, lbl, round(hrs, 2), round(100 * mean(near0), 2), round(e0, 2), ...
                round(mean(near0) * 100 / e0, 2), round(100 * mean(nearG), 2), round(eG, 2), round(mean(nearG) * 100 / eG, 2), ...
                round(100 * mean(near0(S)), 2)}; %#ok<AGROW>
        end
    end
    vn = {'period', 'video', 'phase', 'hours', 'near0Pct', 'expected0Pct', 'ratio0', 'nearGapPct', 'expectedGapPct', ...
          'ratioGap', 'restingNear0Pct'};
    if isempty(rows), rows = cell(0, numel(vn)); end
    R = cell2table(rows, 'VariableNames', vn);
    disp(R)
    for ph_ = {'light', 'dark'}
        m = strcmp(R.phase, ph_{1}); if ~any(m), continue; end
        w = R.hours(m); wm = @(v) sum(w .* v) / sum(w);
        fprintf(['  %-5s %5.1f h: within %g mm %.2f%% vs %.2f%% expected (ratio %.2f); %g-%g mm %.2f%% vs %.2f%% ', ...
                 '(ratio %.2f); resting animals within %g mm %.2f%%\n'], ph_{1}, sum(w), opt.ZoneMm, wm(R.near0Pct(m)), ...
                wm(R.expected0Pct(m)), wm(R.near0Pct(m)) / wm(R.expected0Pct(m)), opt.GapMm, opt.ZoneMm, ...
                wm(R.nearGapPct(m)), wm(R.expectedGapPct(m)), wm(R.nearGapPct(m)) / wm(R.expectedGapPct(m)), ...
                opt.ZoneMm, wm(R.restingNear0Pct(m)));
    end
    fprintf(['  Compare the %g-%g mm ratio with speakerWall (tracking-free) for the same session; the 0-%g mm ratio\n', ...
             '  includes animals touching the earphone, which only SLEAP can see.\n'], opt.GapMm, opt.ZoneMm, opt.ZoneMm);
    if opt.Plot
        figure('Color', 'w', 'Name', 'SLEAP positions and earphone outline'); hold on; axis equal ij;
        k = find(~[seg.none] & ~cellfun(@isempty, {seg.poly}), 1);
        plot(X(:), Y(:), '.', 'Color', [0.6 0.6 0.6], 'MarkerSize', 1);
        for kk = 1:numel(seg)
            if seg(kk).none || isempty(seg(kk).poly), continue; end
            plot(seg(kk).poly([1:end 1], 1), seg(kk).poly([1:end 1], 2), 'r-');
            if size(seg(kk).cable, 1) >= 2, plot(seg(kk).cable(:, 1), seg(kk).cable(:, 2), 'r--'); end
        end
        th = linspace(0, 2 * pi, 200); plot(cx + Rw * cos(th), cy + Rw * sin(th), 'b-');
        title({'SLEAP positions (grey), earphone outlines (red), fitted wall (blue)', ...
               'the outlines should sit on the gap the animals leave; if they are offset, the videos differ in size'});
        if ~isempty(k), xlim([cx - Rw - 20, cx + Rw + 20]); ylim([cy - Rw - 20, cy + Rw + 20]); end
    end
end


function d = distPoly(X, poly)
    d = distLine(X, poly([1:end 1], :));
    d(inpolygon(X(:, 1), X(:, 2), poly(:, 1), poly(:, 2))) = 0;
end


function d = distLine(X, L)
    d = inf(size(X, 1), 1);
    for i = 1:size(L, 1) - 1
        a = L(i, :); v = L(i + 1, :) - a; l2 = max(sum(v .^ 2), eps);
        s = min(1, max(0, ((X(:, 1) - a(1)) * v(1) + (X(:, 2) - a(2)) * v(2)) / l2));
        d = min(d, hypot(X(:, 1) - a(1) - s * v(1), X(:, 2) - a(2) - s * v(2)));
    end
end


function [cx, cy, R] = fitWall(x, y)
    ok = isfinite(x) & isfinite(y); x = x(ok); y = y(ok);
    xs = sort(x); ys = sort(y); q = @(v, p) v(max(1, round(p * numel(v))));
    cx = (q(xs, 0.01) + q(xs, 0.99)) / 2; cy = (q(ys, 0.01) + q(ys, 0.99)) / 2;
    g = exp(-(-6:6) .^ 2 / 8); g = g / sum(g);
    for it = 1:4
        a = atan2(y - cy, x - cx); r = hypot(x - cx, y - cy);
        rmax = ceil(q(sort(r), 0.999)) + 5; nsec = max(8, min(36, floor(numel(r) / 60)));
        sec = min(nsec, floor((a + pi) / (2 * pi) * nsec) + 1);
        ex = []; ey = [];
        for s = 1:nsec
            m = sec == s;
            if sum(m) < 20, continue; end
            h = conv(accumarray(min(rmax, floor(r(m)) + 1), 1, [rmax 1])', g, 'same');
            [pk, ip] = max(h); ie = find(h(ip:end) < 0.2 * pk, 1);
            if isempty(ie), continue; end
            re = ip + ie - 2; am = angle(mean(exp(1i * a(m))));
            ex(end + 1) = cx + re * cos(am); ey(end + 1) = cy + re * sin(am); %#ok<AGROW>
        end
        Am = [ex(:), ey(:), ones(numel(ex), 1)]; sol = Am \ (ex(:) .^ 2 + ey(:) .^ 2);
        cx = sol(1) / 2; cy = sol(2) / 2; R = sqrt(sol(3) + cx ^ 2 + cy ^ 2);
    end
end
