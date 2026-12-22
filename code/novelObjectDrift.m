function N = novelObjectDrift(driftFile, varargin)
%NOVELOBJECTDRIFT  Novel-object test without identities: where the animals
%were before and after an object (the earphone) was added, from the
%tracking-free samples of groupActivity / runSessions (drift.mat).
%
%   N = novelObjectDrift('G:\...\out\10-4_29Jul\drift.mat', 'SplitAt', 2.25)
%   N = novelObjectDrift(file, 'SplitAt', '15:10', 'StartTime', '2019-07-29 12:55')
%   N = novelObjectDrift(file, 'SplitAt', 2.25, 'ObjectXY', 'click')
%
%   Every 30 s the drift analysis followed each detected animal for 3 s and
%   stored its position and class (still / drifting / swimming / in place).
%   Here, per sample (light phase only):
%     - share of the followed animals in the OBJECT ZONE: a ring around the
%       object from 'GapMm' (the detection excludes dark objects plus a
%       margin, so animals touching the object cannot be seen) to 'ZoneMm'
%     - share of the animals at the wall that are on the STRETCH OF WALL next
%       to the object ('SectorDeg' wide)
%     - share still, near the wall, in the centre; animals detected per sample
%   'Before' = the same spot before the object was there, so after/before
%   shows attraction (> 1) or avoidance (< 1) of the object, not of the spot.
%
%   Positions are expressed in jar radii, each period relative to its own
%   fitted wall, so a jar or camera shift when the object goes in (or between
%   sessions) does not matter.
%
%   Statistics without identities: samples close in time are not
%   independent, so the before/after difference is tested by shuffling
%   20-min blocks of samples between before and after ('BlockMin'). The
%   drift control repeats this for the first vs second half of "before".
%
%   Options
%     'SplitAt'    when the object went in: hours from the session start, or a
%                  clock time with 'StartTime'
%     'StartTime'  session start (only for clock times)
%     'SettleMin'  minutes after SplitAt left out (default 30; handling)
%     'BeforeMin'  use at most this many minutes before (default all)
%     'AfterMin'   use at most this many minutes after (default all)
%     'ObjectXY'   [x y r] px, or 'click', or [] = found from the frame
%                  difference after - before (largest new dark object)
%     'GapMm'      default 3 (exclusion margin around the object)
%     'ZoneMm'     default 12 (outer edge of the zone, from the object's edge)
%     'SectorDeg'  default 40
%     'WallMm'     near-wall band, default 5
%     'PxPerMm'    scale (default 4.97; or the calibration .mat)
%     'FrameRate'  real frames/s if the file header is wrong (as in groupActivity)
%     'NShuffle'   default 2000
%     'Plot'       default true

    p = inputParser;
    p.addParameter('SplitAt', []);
    p.addParameter('StartTime', []);
    p.addParameter('SettleMin', 30);
    p.addParameter('BeforeMin', Inf);
    p.addParameter('AfterMin', 180);
    p.addParameter('BeforeFile', {});
    p.addParameter('BeforeHours', []);
    p.addParameter('ObjectXY', []);
    p.addParameter('GapMm', 3);
    p.addParameter('ZoneMm', 12);
    p.addParameter('SectorDeg', 40);
    p.addParameter('OpenSectorDeg', 90);
    p.addParameter('WallMm', 5);
    p.addParameter('PxPerMm', 4.97);
    p.addParameter('FrameRate', []);
    p.addParameter('BlockMin', 20);
    p.addParameter('NShuffle', 2000);
    p.addParameter('Plot', true);
    p.parse(varargin{:});
    rng(1);   % fixed seed: shuffle/rotation P values are the same in every run
    opt = p.Results;
    if isempty(opt.SplitAt), error('novelObjectDrift:split', 'Give ''SplitAt''.'); end
    pxmm = opt.PxPerMm;
    if ischar(pxmm) || isstring(pxmm), c = load(pxmm); pxmm = c.cal.pxPerMm; end
    bfiles = opt.BeforeFile; if ischar(bfiles) || isstring(bfiles), bfiles = cellstr(bfiles); end

    % ---- current session ---------------------------------------------------------------
    L = load(driftFile); D = L.D; S = D.samples;
    ts = splitSec(opt.SplitAt, opt.StartTime, D);
    t = [S.t]'; ph = [S.phase]';
    fprintf('%s: %d samples, %.1f h; object in at %.2f h (%.0f min) from the session start\n', driftFile, numel(S), ...
            (t(end) - t(1)) / 3600, ts / 3600, ts / 60);
    befC = ph == 1 & t < ts & t >= ts - opt.BeforeMin * 60;
    aft = ph == 1 & t >= ts + opt.SettleMin * 60 & t < ts + opt.SettleMin * 60 + opt.AfterMin * 60;
    P = samplePositions(S);                                  % x y class sampleIdx (px)
    % wall per period: the jar may move when the object goes in
    [wA, nA] = fitPart(P, aft);
    [wB, nB] = fitPart(P, befC);
    if nB < 600
        fprintf('  (only %d positions before the object in this session: using the wall fitted after)\n', nB); wB = wA;
    end
    fprintf('  wall after: centre (%.0f, %.0f), radius %.0f px = %.1f mm; before: centre (%.0f, %.0f), radius %.0f px (shift %.1f mm)\n', ...
            wA(1), wA(2), wA(3), wA(3) / pxmm, wB(1), wB(2), wB(3), hypot(wA(1) - wB(1), wA(2) - wB(2)) / pxmm);
    Rmm = wA(3) / pxmm;

    % normalised positions (jar radius = 1), period by period
    Q = normPos(P, S, befC, wB, aft, wA);                    % xn yn class sampleIdx
    seg = zeros(numel(S), 1); seg(befC) = 2; seg(aft) = 3;
    fileId = ones(numel(S), 1); tt = t; phAll = ph;

    % ---- previous session(s) as a longer baseline ----------------------------------------
    for b = 1:numel(bfiles)
        Lb = load(bfiles{b}); Sb = Lb.D.samples; tb_ = [Sb.t]'; phb = [Sb.phase]';
        use = phb == 1;
        if ~isempty(opt.BeforeHours), use = use & tb_ >= opt.BeforeHours(1) * 3600 & tb_ <= opt.BeforeHours(2) * 3600; end
        Pb = samplePositions(Sb);
        [wb, nb] = fitPart(Pb, true(numel(Sb), 1));
        Qb = normPos(Pb, Sb, use, wb, false(numel(Sb), 1), wb);
        fprintf('  baseline from %s: %d light samples (%.1f h), wall radius %.1f mm\n', bfiles{b}, sum(use), sum(use) * 30 / 3600, wb(3) / pxmm);
        Qb(:, 4) = Qb(:, 4) + numel(seg);
        Q = [Q; Qb]; %#ok<AGROW>
        sg = zeros(numel(Sb), 1); sg(use) = 1;
        seg = [seg; sg]; fileId = [fileId; repmat(1 + b, numel(Sb), 1)]; tt = [tt; tb_]; phAll = [phAll; phb]; %#ok<AGROW>
    end
    bef = seg == 1 | seg == 2; aft = seg == 3;
    fprintf('  light-phase samples: %d before (%.1f h; %d from this session), %d after (%.1f h, from %g min after the split)\n', ...
            sum(bef), sum(bef) * 30 / 3600, sum(seg == 2), sum(aft), sum(aft) * 30 / 3600, opt.SettleMin);
    if sum(bef) < 40 || sum(aft) < 40
        error('novelObjectDrift:short', 'Need at least 20 min of light-phase samples before and after.');
    end
    if sum(seg == 2) < 120 && isempty(bfiles)
        fprintf('  NOTE: less than 1 h before the object; add the previous session with ''BeforeFile''.\n');
    end

    % ---- the object (located in this session's images) ----------------------------------
    nS0 = numel(L.D.samples);
    obj = opt.ObjectXY; how = 'given';
    if isempty(obj) || ischar(obj)
        bm = befC; if sum(bm) < 5, bm = (1:nS0)' <= 5; end
        [obj, Dimg] = locateObject(D, L.D.samples, bm, aft(1:nS0), wA(1), wA(2), wA(3), ischar(obj), opt);
        how = ternary(ischar(opt.ObjectXY), 'clicked', 'found from the frame difference');
    else
        Dimg = [];
    end
    if isempty(obj), error('novelObjectDrift:obj', 'Object not found; use ''ObjectXY'', ''click''.'); end
    on = [(obj(1) - wA(1)) / wA(3), (obj(2) - wA(2)) / wA(3), obj(3) / wA(3)];   % normalised
    thObj = atan2(on(2), on(1));
    fprintf('  object (%s): (%.0f, %.0f) px, radius %.1f mm, %.1f mm from the wall (%.1f mm from the centre), at %.0f deg\n', ...
            how, obj(1), obj(2), on(3) * Rmm, (1 - hypot(on(1), on(2))) * Rmm, hypot(on(1), on(2)) * Rmm, mod(thObj * 180 / pi, 360));
    atWall = (1 - hypot(on(1), on(2))) * Rmm - on(3) * Rmm < opt.WallMm + 3;

    % ---- per position ----------------------------------------------------------------------
    mm = @(v) v * Rmm;                                       % normalised -> mm
    dO = mm(hypot(Q(:, 1) - on(1), Q(:, 2) - on(2)) - on(3));
    inZone = dO >= opt.GapMm & dO <= opt.ZoneMm;
    dW = mm(1 - hypot(Q(:, 1), Q(:, 2)));
    nearW = dW <= opt.WallMm;
    ang = atan2(Q(:, 2), Q(:, 1));
    dAng = abs(angle(exp(1i * (ang - thObj))));
    inSec = nearW & dAng <= opt.SectorDeg / 2 * pi / 180;
    offW = ~nearW;
    towards = offW & dAng <= opt.OpenSectorDeg / 2 * pi / 180;
    still = Q(:, 3) == 0;
    zoneArea = pi * ((on(3) * Rmm + opt.ZoneMm) ^ 2 - (on(3) * Rmm + opt.GapMm) ^ 2) / (pi * Rmm ^ 2);
    fprintf(['  object zone %g-%g mm from its edge (%.1f%% of the jar area); open water facing the object: %g deg ', ...
             '(chance %.0f%% of animals away from the wall)\n'], opt.GapMm, opt.ZoneMm, 100 * zoneArea, opt.OpenSectorDeg, ...
            100 * opt.OpenSectorDeg / 360);
    if ~atWall
        fprintf('  The object is in open water, so the wall-stretch measures are not meaningful here.\n');
    end

    % ---- per sample --------------------------------------------------------------------------
    nS = numel(seg); M = nan(nS, 8);
    names = {'animals followed per sample', 'in object zone (% of animals)', ...
             'away from wall, facing the object (% of off-wall animals)', 'near wall (% of animals)', ...
             'away from the wall (% of animals)', 'still (% of animals)', ...
             'wall stretch next to object (% of wall animals)', 'still animals in object zone (% of still animals)'};
    for k = 1:nS
        m = Q(:, 4) == k; n = sum(m); M(k, 1) = n;
        if n == 0, continue; end
        M(k, 2) = 100 * mean(inZone(m));
        o = m & offW;
        if any(o), M(k, 3) = 100 * mean(towards(o)); end
        M(k, 4) = 100 * mean(nearW(m)); M(k, 5) = 100 * mean(offW(m)); M(k, 6) = 100 * mean(still(m));
        w = m & nearW; if any(w), M(k, 7) = 100 * mean(inSec(w)); end
        sm = m & still; if any(sm), M(k, 8) = 100 * mean(inZone(sm)); end
    end
    blk = fileId * 1e6 + floor(tt / (opt.BlockMin * 60));
    ib = find(bef); [~, o] = sortrows([fileId(ib) == 1, tt(ib)]);   % previous session(s) first, then this one
    ib = ib(o); h = floor(numel(ib) / 2);
    b1 = false(nS, 1); b2 = b1; b1(ib(1:h)) = true; b2(ib(h + 1:end)) = true;
    fprintf('\n  %-58s %8s %8s %9s | drift control (1st vs 2nd half of before)\n', 'measure (mean of samples)', 'before', 'after', 'p (blocks)');
    rows = {};
    for q = 1:size(M, 2)
        if q == 7 && ~atWall, continue; end
        [d1, p1] = blockTest(M(:, q), bef, aft, blk, opt.NShuffle);
        [~, p2] = blockTest(M(:, q), b1, b2, blk, opt.NShuffle);
        fprintf('  %-58s %8.2f %8.2f %9.3f | %.2f -> %.2f (p = %.3f)\n', names{q}, mean(M(bef, q), 'omitnan'), ...
                mean(M(aft, q), 'omitnan'), p1, mean(M(b1, q), 'omitnan'), mean(M(b2, q), 'omitnan'), p2);
        rows(end + 1, :) = {names{q}, mean(M(bef, q), 'omitnan'), mean(M(aft, q), 'omitnan'), d1, p1, ...
                            mean(M(b1, q), 'omitnan'), mean(M(b2, q), 'omitnan'), p2}; %#ok<AGROW>
    end
    if ~isempty(bfiles)
        fprintf('  before split by source: previous session(s) / this session: ');
        fprintf('%s\n', strjoin(arrayfun(@(q) sprintf('%s %.2f / %.2f', names{q}(1:min(end, 18)), ...
                mean(M(seg == 1, q), 'omitnan'), mean(M(seg == 2, q), 'omitnan')), [2 3 4], 'UniformOutput', false), '; '));
    end
    fprintf(['\n  after/before: object zone %.2f, facing the object %.2f (> 1 = attraction, < 1 = avoidance).\n', ...
             '  If "animals followed per sample" drops after, part of the change may be animals hidden next to the object.\n'], ...
            mean(M(aft, 2), 'omitnan') / max(mean(M(bef, 2), 'omitnan'), eps), ...
            mean(M(aft, 3), 'omitnan') / max(mean(M(bef, 3), 'omitnan'), eps));

    % ---- time course (this session), 10-min bins around the split -----------------------
    c0 = fileId == 1;
    binS = 600; e = (floor((min(tt(c0)) - ts) / binS):ceil((max(tt(c0)) - ts) / binS)) * binS + ts;
    tc = (e(1:end - 1) + e(2:end))' / 2; TC = nan(numel(tc), 3);
    for k = 1:numel(tc)
        m = c0 & tt >= e(k) & tt < e(k + 1) & phAll == 1;
        if sum(m) >= 6, TC(k, :) = [mean(M(m, 2), 'omitnan'), mean(M(m, 3), 'omitnan'), mean(M(m, 1), 'omitnan')]; end
    end
    base = [mean(M(seg == 1, 2), 'omitnan'), mean(M(seg == 1, 3), 'omitnan'), mean(M(seg == 1, 1), 'omitnan')];
    N.table = cell2table(rows, 'VariableNames', {'measure', 'before', 'after', 'difference', 'p', 'before1stHalf', ...
                                                 'before2ndHalf', 'pDrift'});
    N.timecourse = array2table([(tc - ts) / 60, TC], 'VariableNames', {'minFromSplit', 'zonePct', 'facingObjectPct', 'animalsFollowed'});
    N.object = obj; N.objectNorm = on; N.wallAfter = wA; N.wallBefore = wB; N.split = ts; N.samples = M; N.names = names;
    out = fullfile(fileparts(driftFile), 'novel_object.xlsx');
    try
        writetable(N.table, out, 'Sheet', 'before vs after');
        writetable(N.timecourse, out, 'Sheet', 'time course');
        fprintf('  Saved %s\n', out);
    catch err
        fprintf('  Could not write %s: %s\n', out, err.message);
    end
    if opt.Plot, plotIt(N, Q, bef, aft, Dimg, opt, Rmm, tc, TC, ts, thObj, base, ~isempty(bfiles)); end
end


function P = samplePositions(S)
    P = zeros(0, 4);
    for k = 1:numel(S)
        v = S(k).vectors;
        if isempty(v), continue; end
        P = [P; v(:, 1:2), v(:, 7), repmat(k, size(v, 1), 1)]; %#ok<AGROW>
    end
end


function [w, n] = fitPart(P, sel)
    m = ismember(P(:, 4), find(sel)); n = sum(m);
    w = [NaN NaN NaN];
    if n < 200, return; end
    [cx, cy, R] = fitWall(P(m, 1), P(m, 2)); w = [cx cy R];
end


function Q = normPos(P, S, selB, wB, selA, wA)
% positions in jar-radius units, each period with its own wall
    Q = P; Q(:, 1:2) = NaN;
    mB = ismember(P(:, 4), find(selB)); mA = ismember(P(:, 4), find(selA));
    rest = ~mB & ~mA;
    Q(mB, 1) = (P(mB, 1) - wB(1)) / wB(3); Q(mB, 2) = (P(mB, 2) - wB(2)) / wB(3);
    Q(mA | rest, 1) = (P(mA | rest, 1) - wA(1)) / wA(3); Q(mA | rest, 2) = (P(mA | rest, 2) - wA(2)) / wA(3);
end


% =========================================================================
function [d, p] = blockTest(x, mA, mB, blk, nShuf)
% difference of means (B - A); null: whole blocks reassigned between A and B
    d = mean(x(mB), 'omitnan') - mean(x(mA), 'omitnan'); p = NaN;
    ba = unique(blk(mA & isfinite(x))); bb = unique(blk(mB & isfinite(x)));
    allB = [ba; bb]; nA = numel(ba);
    if numel(ba) < 2 || numel(bb) < 2 || ~isfinite(d), return; end
    sums = zeros(numel(allB), 1); cnt = sums;
    for i = 1:numel(allB)
        m = blk == allB(i) & (mA | mB) & isfinite(x);
        sums(i) = sum(x(m)); cnt(i) = sum(m);
    end
    c = 0;
    for s = 1:nShuf
        o = randperm(numel(allB)); a = o(1:nA); b = o(nA + 1:end);
        dd = sum(sums(b)) / sum(cnt(b)) - sum(sums(a)) / sum(cnt(a));
        c = c + (abs(dd) >= abs(d));
    end
    p = (1 + c) / (1 + nShuf);
end


function ts = splitSec(v, t0, D)
    if isnumeric(v), ts = v * 3600; return; end
    if isempty(t0)
        if isfield(D.options, 'StartTime') && ~isempty(D.options.StartTime), t0 = D.options.StartTime;
        else, error('novelObjectDrift:start', 'A clock time in ''SplitAt'' needs ''StartTime''; or give hours.'); end
    end
    if ischar(t0) || isstring(t0), t0 = datenum(char(t0)); end
    x = sscanf(strrep(char(v), '.', ':'), '%d:%d:%d'); x(end + 1:3) = 0;
    ts = x(1) * 3600 + x(2) * 60 + x(3) - (t0 - floor(t0)) * 86400;
    if ts < 0, ts = ts + 86400; end
end


function [obj, Dimg] = locateObject(D, S, bef, aft, cx, cy, R, doClick, opt)
% mean of 20 frames before and after (brightness-normalised); the object =
% the largest region that got clearly darker inside the jar
    obj = []; Dimg = [];
    M = cell(1, 2); sel = {find(bef), find(aft)};
    for w = 1:2
        idx = sel{w}(round(linspace(1, numel(sel{w}), 20)));
        acc = []; n = 0;
        for k = idx(:)'
            if ~isfield(S, 'video') || isnan(S(k).video), continue; end
            try
                img = double(readFrameSafe(D.videos{S(k).video}, S(k).frame));
            catch
                continue
            end
            img = img(:, :, 1); img = img / median(img(:));
            if isempty(acc), acc = img; else, acc = acc + img; end
            n = n + 1;
        end
        if n == 0, return; end
        M{w} = acc / n;
    end
    Dimg = M{2} - M{1};
    if doClick
        f = figure('Color', 'w', 'Name', 'Click the object');
        imagesc(M{2}); axis image; colormap gray; title('Click the centre of the object, then a point on its edge');
        [x, y] = ginput(2); close(f);
        obj = [x(1), y(1), hypot(x(2) - x(1), y(2) - y(1))]; return
    end
    [H, W] = size(Dimg); [gx, gy] = meshgrid(1:W, 1:H);
    Ds = Dimg; Ds(hypot(gx - cx, gy - cy) > 1.05 * R) = 0;
    g = exp(-(-6:6) .^ 2 / 8); g = g / sum(g); Ds = conv2(g, g, Ds, 'same');
    thr = 0.5 * min(Ds(:));
    if thr > -0.05, return; end
    Lb = bwlabel(Ds < thr);
    if max(Lb(:)) == 0, return; end
    st = regionprops(Lb, 'Area', 'Centroid');
    [~, j] = max([st.Area]);
    obj = [st(j).Centroid, sqrt(st(j).Area / pi)];
end


function [cx, cy, R] = fitWall(x, y)
% outer edge of the dense ring of positions (as in sleapWall)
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


function plotIt(N, Q, bef, aft, Dimg, opt, Rmm, tc, TC, ts, thObj, base, haveBase)
    f = figure('Color', 'w', 'Name', 'Novel object (no identities)', 'Position', [80 60 1300 780]);
    o = N.object; wA = N.wallAfter; on = N.objectNorm; ang = linspace(0, 2 * pi, 200);
    ax = subplot(2, 3, 1, 'Parent', f); hold(ax, 'on');
    if ~isempty(Dimg), imagesc(ax, Dimg); colormap(ax, gray); colorbar(ax); end
    set(ax, 'YDir', 'reverse'); axis(ax, 'image');
    plot(ax, wA(1) + wA(3) * cos(ang), wA(2) + wA(3) * sin(ang), 'c-');
    pxmm = wA(3) / Rmm;
    for rr2 = [0, opt.GapMm, opt.ZoneMm] * pxmm + o(3)
        plot(ax, o(1) + rr2 * cos(ang), o(2) + rr2 * sin(ang), 'r:');
    end
    title(ax, 'after - before; object and zone (red)'); set(ax, 'XTick', [], 'YTick', []);
    nm = {'before', 'after'}; mk = {bef, aft};
    for w = 1:2
        ax = subplot(2, 3, 1 + w, 'Parent', f); hold(ax, 'on');
        m = ismember(Q(:, 4), find(mk{w})) & isfinite(Q(:, 1));
        ed = linspace(-1.1, 1.1, 70); n = numel(ed) - 1;
        ix = floor((Q(m, 1) - ed(1)) / (ed(2) - ed(1))) + 1; iy = floor((Q(m, 2) - ed(1)) / (ed(2) - ed(1))) + 1;
        ok = ix >= 1 & ix <= n & iy >= 1 & iy <= n;
        H = accumarray([ix(ok), iy(ok)], 1, [n n]);
        imagesc(ax, ed, ed, log10(H' / max(sum(H(:)), 1) + 1e-5)); axis(ax, 'image'); set(ax, 'YDir', 'reverse');
        colormap(ax, hot);
        plot(ax, cos(ang), sin(ang), 'w:');
        plot(ax, on(1) + on(3) * cos(ang), on(2) + on(3) * sin(ang), 'c-', 'LineWidth', 1.2);
        for s2 = thObj + [-1 1] * opt.OpenSectorDeg / 2 * pi / 180
            plot(ax, [0 cos(s2)], [0 sin(s2)], 'c:');
        end
        set(ax, 'XTick', [], 'YTick', []); title(ax, sprintf('%s (light, jar radius units)', nm{w}));
    end
    x = (tc - ts) / 60;
    lab = {'in object zone (% of animals)', 'off the wall, facing the object (% of off-wall animals)', 'animals followed per sample'};
    for q = 1:3
        ax = subplot(2, 3, 3 + q, 'Parent', f); hold(ax, 'on');
        plot(ax, x, TC(:, q), 'k.-', 'LineWidth', 1.2);
        yl = ylim(ax); plot(ax, [0 0], yl, 'r-'); plot(ax, opt.SettleMin * [1 1], yl, 'r:');
        if haveBase, plot(ax, xlim(ax), base(q) * [1 1], 'b--'); end
        if q == 2, plot(ax, xlim(ax), opt.OpenSectorDeg / 360 * 100 * [1 1], 'k:'); end
        xlabel(ax, 'min from the object going in (10-min bins, light)'); ylabel(ax, lab{q}); box(ax, 'on');
        if q == 1 && haveBase, title(ax, 'blue dashed = previous session (baseline)'); end
    end
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end
