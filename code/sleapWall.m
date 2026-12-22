function W = sleapWall(A, varargin)
%SLEAPWALL  Wall-following (thigmotaxis) and circling from the per-animal
%SLEAP tracks returned by sleapIndividuals.
%
%   A = sleapIndividuals(..., 'LinkBy', 'names', 'MaxJumpPx', 150, 'RestSpeedMm', 2.5);
%   W = sleapWall(A);
%   W = sleapWall(A, 'WallMm', 5, 'Arena', [cx cy r])
%
%   The wall is fitted from the dense ring of positions along it: in each of
%   72 sectors, the radius where the density falls to 20% of the ring's peak
%   on its outer side; a circle is fitted through these points. Stray
%   positions outside the wall (reflections in the glass, the rim) do not
%   pull it outward. Check it in the first figure, or give 'Arena' as
%   [centre x, centre y, radius] in pixels. Distances are in mm if A has
%   a scale (PxPerMm), else in px. Clockwise / counterclockwise are as seen
%   in the video image.
%
%   Per animal and phase (light / dark):
%     nearWall %      time within 'WallMm' of the wall (all / moving / resting)
%     wallDist        median distance from the wall
%     laps/h          full circuits along the wall per hour
%     clockwise %     share of along-wall swimming that is clockwise
%     reversals/h     changes of circling direction (each direction held >= 'MinDirS')
%     crossings/h     excursions into the centre (further than 'CentreMm' from the wall)
%   Dark vs light compared with sign tests across animals.
%
%   Group:
%     direction agreement: while >= 2 animals swim along the wall, how often
%     they circle the same way, against direction timelines shifted by
%     5-30 min (as for rest synchrony).
%     rest places: whether resting animals prefer particular sectors of the
%     wall (resultant length of their angles; 0 = evenly spread, 1 = one spot),
%     and whether the animals share them.
%
%   Options
%     'WallMm'     near-wall band (default 5 mm; ~ one body length)
%     'CentreMm'   an excursion counts as a centre crossing beyond this (default 15)
%     'MinDirS'    a circling direction must last this long to count (default 3 s)
%     'Arena'      [cx cy r] px (default: fitted)
%     'NShuffle'   default 200
%     'OutFile'    xlsx (default next to sleapIndividuals' output, *_wall.xlsx)
%     'BlockMin'   rest-spot test: blocks of this many minutes are shuffled
%                  between two periods (default 10)
%     'GapMin'     a tracking gap longer than this splits a period (default 30)
%     'MinRestMin' minutes of rest at the wall needed per period (default 5)
%     'LightFrames' frames per phase averaged for the light map (default 40;
%                  0 = skip the light analysis)
%     'Plot'       default true
%
%   Novel object (e.g. the earphone added to the jar):
%     'SplitAt'    when the object went in: clock time ('15:17') or hours from
%                  the session start. Before and after are compared within
%                  the light phase only (so light/dark does not mix in).
%                  Leave out the handling itself with sleapIndividuals'
%                  'Exclude'.
%     'SettleMin'  minutes after SplitAt not used for 'after' (default 30)
%     'ObjectXY'   [x y r] of the object in px; default: found from the
%                  difference between frames after and before (the largest
%                  new dark object in the jar); 'click' to click it yourself
%     'ObjectZoneMm' zone around the object's edge (default 10 mm)
%     'ObjectSectorDeg' width of the stretch of wall next to the object
%                  (default 40 deg, centred on the object's direction): for
%                  animals that hug the wall, the share of their wall time
%                  spent there is the more telling measure
%   Per animal, before vs after: rest %, speed, near-wall %, centre
%   crossings, and time in the object zone. The zone is the same spot before
%   the object was there, so 'after / before' shows whether animals seek or
%   avoid the object rather than that spot. A drift control compares the
%   first and second half of 'before' the same way.
%
%   Light along the wall: frames from the light and the dark phase are
%   averaged (the NIR camera sees infrared plus visible light; with the
%   infrared constant, light minus dark = the visible light). The brightness
%   along the wall band is compared, angle by angle, with where the animals
%   rest and swim in each phase (correlation; p from rotating the animals'
%   profile around the jar, which keeps its clumpiness). A tracking control
%   checks whether tracks are lost more often in bright parts of the wall,
%   which would make animals look as if they avoid them.
%
%   Rest spot per period: the session is split into periods at every light
%   switch and every tracking gap > 'GapMin' (e.g. light / early dark / late
%   dark / light). For each animal the preferred rest angle is compared
%   between periods; p from shuffling 'BlockMin'-minute blocks between the
%   two periods (keeps the slow, sticky nature of rest spots). Pairs of
%   periods with the same phase are the control: if spots move as much
%   within a phase as across a switch, the light is not what moves them.

    p = inputParser;
    p.addParameter('WallMm', 5);
    p.addParameter('CentreMm', 15);
    p.addParameter('MinDirS', 3);
    p.addParameter('Arena', []);
    p.addParameter('NShuffle', 200);
    p.addParameter('OutFile', '');
    p.addParameter('Plot', true);
    p.addParameter('BlockMin', 10);
    p.addParameter('GapMin', 30);
    p.addParameter('MinRestMin', 5);
    p.addParameter('LightFrames', 40);
    p.addParameter('SplitAt', []);
    p.addParameter('SettleMin', 30);
    p.addParameter('ObjectXY', []);
    p.addParameter('ObjectZoneMm', 10);
    p.addParameter('ObjectSectorDeg', 40);
    p.parse(varargin{:});
    rng(1);   % fixed seed: shuffle/rotation P values are the same in every run
    opt = p.Results;

    b = A.blocks(1);
    if ~isfield(b, 'ph')
        error('sleapWall:old', 'Run the current sleapIndividuals first; A lacks the per-sample data.');
    end
    t = b.t; X = b.X; Y = b.Y; lab = b.labels; nA = numel(lab);
    ph = b.ph; rest = b.rest; spd = b.spd;
    dtm = median(diff(t));
    pxmm = A.pxPerMm;
    if isnan(pxmm), uf = 1; un = 'px'; else, uf = 1 / pxmm; un = 'mm'; end
    toPx = @(mm) mm / uf;                        % mm -> px (identity without a scale)

    % ---- arena -------------------------------------------------------------------
    if isempty(opt.Arena)
        [cx, cy, R, Rpath] = fitWall(X(:), Y(:));
        how = 'outer edge of the ring the animals swim along';
        fprintf('The animals'' ring peaks at radius %.1f %s; the wall is taken where it fades outward.\n', Rpath * uf, un);
    else
        cx = opt.Arena(1); cy = opt.Arena(2); R = opt.Arena(3); how = 'given';
    end
    fprintf('Arena (%s): centre (%.0f, %.0f) px, radius %.0f px = %.1f %s (diameter %.1f %s)\n', ...
            how, cx, cy, R, R * uf, un, 2 * R * uf, un);
    expNear = 100 * (1 - max(0, (R * uf - opt.WallMm) / (R * uf)) ^ 2);
    fprintf(['If the animals were spread evenly over the arena, %.0f%% of their time would fall within %g %s of ', ...
             'the wall (the chance level for the near-wall %%)\n'], expNear, opt.WallMm, un);

    % ---- per sample --------------------------------------------------------------
    dx = X - cx; dy = Y - cy;
    r = hypot(dx, dy);
    dWall = max(R - r, 0) * uf;                                  % distance from wall
    th = atan2(dy, dx);                                          % image coords: + = clockwise on screen
    % angular velocity over +-1 s (same window as the speed)
    k = max(1, round(1 / dtm));
    omega = nan(size(th));
    for a = 1:nA
        u = unwrapNan(th(:, a));
        i0 = (1:numel(t))' - k; i1 = (1:numel(t))' + k;
        ok = i0 >= 1 & i1 <= numel(t);
        i0 = max(i0, 1); i1 = min(i1, numel(t));
        span = t(i1) - t(i0);
        w = (u(i1) - u(i0)) ./ span;
        w(~ok | span > 2.5 * k * dtm | span <= 0) = NaN;
        omega(:, a) = w;
    end
    vt = omega .* r;                                             % tangential speed, px/s (+ = clockwise)
    thr = A.restSpeedPx;
    nearB = toPx(opt.WallMm);
    near = (R - r) < nearB & isfinite(r);
    moving = ~rest & isfinite(spd);
    resting = rest & isfinite(spd);
    along = near & moving & abs(vt) > thr;                       % swimming along the wall
    dirn = zeros(size(vt)); dirn(along & vt > 0) = 1; dirn(along & vt < 0) = -1;

    % ---- per animal and phase ----------------------------------------------------
    phName = {'dark', 'light'};
    rows = {}; M = struct();
    for a = 1:nA
        for phs = [0 1]
            m = ph == phs & isfinite(r(:, a));
            if sum(m) * dtm < 600, continue; end
            hrs = sum(m) * dtm / 3600;
            nearAll = 100 * mean(near(m, a));
            mm = m & moving(:, a); mr = m & resting(:, a);
            nearMov = 100 * mean(near(mm, a)); nearRest = 100 * mean(near(mr, a));
            medDist = median(dWall(m, a));
            % laps: summed angular progress while along the wall
            u = unwrapNan(th(:, a)); du = [0; diff(u)]; du(~(m & near(:, a) & moving(:, a)) | ~isfinite(du)) = 0;   % swimming only (no rest jitter)
            du(abs(du) > pi / 2) = 0;                            % no jumps across the arena
            laps = sum(abs(du)) / (2 * pi) / hrs;
            % direction
            dA = dirn(m, a);
            cw = 100 * sum(dA == 1) / max(1, sum(dA ~= 0));
            [rev, ~] = reversals(dirn(:, a), m, t, opt.MinDirS);
            % centre crossings
            cen = m & dWall(:, a) > opt.CentreMm;
            cross = sum(diff([0; cen]) == 1) / hrs;
            rows(end + 1, :) = {lab{a}, phName{phs + 1}, hrs, nearAll, nearMov, nearRest, medDist, laps, cw, ...
                                rev / hrs, cross}; %#ok<AGROW>
            M.(sprintf('a%d_p%d', a, phs)) = [nearAll, nearMov, nearRest, medDist, laps, cw, rev / hrs, cross];
        end
    end
    vn = {'animal', 'phase', 'hours', 'nearWallPct', 'nearWallMovingPct', 'nearWallRestingPct', ...
          sprintf('medianWallDist_%s', un), 'lapsPerHour', 'clockwisePct', 'reversalsPerHour', 'centreCrossingsPerHour'};
    TA = mkT(rows, 'VariableNames', vn);

    fprintf('\nWALL FOLLOWING (near wall = within %g mm; moving/resting by the rest threshold of sleapIndividuals)\n', opt.WallMm);
    fprintf('  %-9s %-6s %6s %7s %7s %7s %8s %7s %6s %9s %8s\n', 'animal', 'phase', 'hours', 'near%', 'moving', ...
            'resting', ['dist ' un], 'laps/h', 'cw %', 'revers/h', 'centre/h');
    for i = 1:size(rows, 1)
        fprintf('  %-9s %-6s %6.1f %6.0f%% %6.0f%% %6.0f%% %8.1f %7.0f %5.0f%% %9.1f %8.1f\n', rows{i, :});
    end
    names = {'near wall %', 'near wall % (moving)', 'near wall % (resting)', ['distance from wall (' un ')'], ...
             'laps per hour', 'clockwise %', 'reversals per hour', 'centre crossings per hour'};
    fprintf('\n  Dark vs light across animals (sign test):\n');
    for q = 1:numel(names)
        d = []; v0 = []; v1 = [];
        for a = 1:nA
            f0 = sprintf('a%d_p0', a); f1 = sprintf('a%d_p1', a);
            if isfield(M, f0) && isfield(M, f1) && isfinite(M.(f0)(q)) && isfinite(M.(f1)(q))
                d(end + 1) = M.(f0)(q) - M.(f1)(q); v0(end + 1) = M.(f0)(q); v1(end + 1) = M.(f1)(q); %#ok<AGROW>
            end
        end
        if isempty(d), continue; end
        fprintf('    %-28s dark %7.1f vs light %7.1f; higher in the dark in %d of %d (p = %.2g)\n', names{q}, ...
                mean(v0), mean(v1), sum(d > 0), numel(d), signTest(d));
    end
    % laterality: does each animal keep a preferred direction in both phases?
    fprintf('\n  Circling direction per animal (clockwise %% dark / light):');
    for a = 1:nA
        f0 = sprintf('a%d_p0', a); f1 = sprintf('a%d_p1', a);
        c0 = NaN; c1 = NaN;
        if isfield(M, f0), c0 = M.(f0)(6); end
        if isfield(M, f1), c1 = M.(f1)(6); end
        fprintf(' %s %.0f/%.0f;', lab{a}, c0, c1);
    end
    fprintf('\n');

    % ---- group: direction agreement ----------------------------------------------
    rowsG = {};
    minS = round(300 / dtm); maxS = round(1800 / dtm);
    fprintf('\n  DIRECTION AGREEMENT (while >= 2 animals swim along the wall: share of time all of them circle the same way)\n');
    for phs = [0 1]
        m = ph == phs;
        if sum(m) * dtm < 600, continue; end                     % phase not in this session
        D = dirn(m, :); n = size(D, 1);
        obs = agreement(D);
        nullv = nan(1, opt.NShuffle);
        if n > 2 * maxS + 10
            for s = 1:opt.NShuffle
                Ds = D;
                for a = 2:nA
                    Ds(:, a) = circshift(D(:, a), (2 * (rand < 0.5) - 1) * (minS + randi(max(1, maxS - minS))));
                end
                nullv(s) = agreement(Ds);
            end
        end
        pv = (1 + sum(nullv >= obs)) / (1 + sum(isfinite(nullv)));
        % pairwise: same direction when both swim along the wall
        pairSame = nan(nA);
        for i = 1:nA - 1
            for j = i + 1:nA
                bo = D(:, i) ~= 0 & D(:, j) ~= 0;
                if sum(bo) > 100, pairSame(i, j) = 100 * mean(D(bo, i) == D(bo, j)); end
            end
        end
        fprintf('    %-6s observed %.0f%%, shifted timelines %.0f%% (p = %.3g); pairs: median %.0f%% same direction\n', ...
                phName{phs + 1}, 100 * obs, 100 * mean(nullv, 'omitnan'), pv, median(pairSame(isfinite(pairSame))));
        rowsG(end + 1, :) = {phName{phs + 1}, 100 * obs, 100 * mean(nullv, 'omitnan'), pv, ...
                             median(pairSame(isfinite(pairSame)))}; %#ok<AGROW>
    end
    TG = mkT(rowsG, 'VariableNames', {'phase', 'sameDirectionPct', 'shiftedPct', 'p', 'pairsMedianSamePct'});

    % ---- rest places along the wall ----------------------------------------------
    fprintf('\n  REST PLACES (angle of resting animals near the wall; R = 0 evenly spread, 1 = one spot)\n');
    rowsR = {}; prefAng = nan(nA, 2);
    for phs = [0 1]
        for a = 1:nA
            m = ph == phs & resting(:, a) & near(:, a);
            if sum(m) < 200, continue; end
            z = mean(exp(1i * th(m, a)));
            prefAng(a, phs + 1) = angle(z);
            rowsR(end + 1, :) = {lab{a}, phName{phs + 1}, sum(m) * dtm / 60, abs(z), mod(rad2deg_(angle(z)), 360)}; %#ok<AGROW>
        end
        pa = prefAng(isfinite(prefAng(:, phs + 1)), phs + 1);
        if numel(pa) >= 2
            zz = mean(exp(1i * pa));
            fprintf('    %-6s animals'' preferred rest angles agree: R = %.2f across %d animals', phName{phs + 1}, abs(zz), numel(pa));
            fprintf(' (%s)\n', ternary(abs(zz) > 0.6, 'they prefer the same part of the wall', 'different places'));
        end
    end
    TR = mkT(rowsR, 'VariableNames', {'animal', 'phase', 'minutesResting', 'R', 'preferredAngleDeg'});
    for i = 1:size(rowsR, 1)
        fprintf('    %-9s %-6s %6.0f min resting at the wall, R = %.2f, preferred angle %3.0f deg\n', rowsR{i, :});
    end
    fprintf(['  (angles: 0 deg = right of the centre in the image, 90 deg = below; a high R for every animal at ', ...
             'the same angle points to a feature of the jar or the lighting there)\n']);

    % ---- rest spot per period: does it move at the light switches? ----------------
    [perId, perTab] = periods(t, ph, A.switchTimes, opt.GapMin * 60);
    nP = size(perTab, 1);
    perName = cell(1, nP); cntL = 0; cntD = 0;
    for q = 1:nP
        if perTab(q, 3) == 1, cntL = cntL + 1; perName{q} = sprintf('light%d', cntL);
        else, cntD = cntD + 1; perName{q} = sprintf('dark%d', cntD); end
    end
    fprintf('\n  REST SPOT PER PERIOD (preferred angle of rest at the wall; R = how concentrated)\n');
    fprintf('    periods: %s\n', strjoin(arrayfun(@(q) sprintf('%s %.1f-%.1f h', perName{q}, perTab(q, 1) / 3600, ...
            perTab(q, 2) / 3600), 1:nP, 'UniformOutput', false), ', '));
    blk = floor((t - t(1)) / (opt.BlockMin * 60));
    Zp = nan(nA, nP); Np = zeros(nA, nP);
    for a = 1:nA
        for q = 1:nP
            m = perId == q & resting(:, a) & near(:, a);
            Np(a, q) = sum(m) * dtm / 60;
            if Np(a, q) >= opt.MinRestMin, Zp(a, q) = mean(exp(1i * th(m, a))); end
        end
    end
    fprintf('    %-9s', 'animal');
    for q = 1:nP, fprintf(' %16s', perName{q}); end
    fprintf('\n');
    for a = 1:nA
        fprintf('    %-9s', lab{a});
        for q = 1:nP
            if isfinite(Zp(a, q)), fprintf('   %4.0f deg R %.2f', mod(angle(Zp(a, q)) * 180 / pi, 360), abs(Zp(a, q)));
            else, fprintf(' %16s', '-'); end
        end
        fprintf('\n');
    end
    % comparisons: consecutive periods, plus same-phase pairs as controls
    cmp = zeros(0, 2);
    for q = 1:nP - 1, cmp(end + 1, :) = [q q + 1]; end %#ok<AGROW>
    for q1 = 1:nP - 2
        for q2 = q1 + 2:nP
            if perTab(q1, 3) == perTab(q2, 3), cmp(end + 1, :) = [q1 q2]; end %#ok<AGROW>
        end
    end
    rowsS = {};
    fprintf('    Shift of the rest spot (degrees; p from shuffling %g-min blocks between the two periods):\n', opt.BlockMin);
    for c = 1:size(cmp, 1)
        q1 = cmp(c, 1); q2 = cmp(c, 2);
        kind = ternary(perTab(q1, 3) ~= perTab(q2, 3), 'across a switch', 'same phase (control)');
        sh = nan(1, nA); pv = sh;
        for a = 1:nA
            if ~isfinite(Zp(a, q1)) || ~isfinite(Zp(a, q2)), continue; end
            [sh(a), pv(a)] = spotShift(th(:, a), resting(:, a) & near(:, a), perId, q1, q2, blk, opt.NShuffle);
            rowsS(end + 1, :) = {lab{a}, perName{q1}, perName{q2}, kind, sh(a), pv(a), abs(Zp(a, q1)), abs(Zp(a, q2))}; %#ok<AGROW>
        end
        ok = isfinite(sh);
        if ~any(ok), continue; end
        fprintf('      %-7s -> %-7s %-22s median shift %4.0f deg; moved (p < 0.05) in %d of %d animals:', ...
                perName{q1}, perName{q2}, ['(' kind ')'], median(sh(ok)), sum(pv(ok) < 0.05), sum(ok));
        for a = find(ok), fprintf(' %s %.0f%s', lab{a}, sh(a), ternary(pv(a) < 0.05, '*', '')); end
        fprintf('\n');
    end
    fprintf(['    (* p < 0.05. A spot moves at the switch if shifts across switches are large and significant\n', ...
             '     while same-phase controls are small. A low R means no clear spot, and its angle means little.)\n']);
    TS = mkT(rowsS, 'VariableNames', {'animal', 'from', 'to', 'comparison', 'shiftDeg', 'p', 'R_from', 'R_to'});

    % ---- light along the wall ------------------------------------------------------
    LW = [];
    if opt.LightFrames > 0 && isfield(A, 'videos')
        LW = lightAlongWall(A, t, ph, th, near, resting, moving, X, cx, cy, R, toPx(opt.WallMm), opt, lab);
    elseif opt.LightFrames > 0
        fprintf('\n  (Light along the wall: rerun the current sleapIndividuals to get the video list in A.)\n');
    end

    % ---- novel object: before vs after ---------------------------------------------
    NO = [];
    if ~isempty(opt.SplitAt)
        NO = novelObject(A, opt, t, ph, X, Y, rest, spd, near, dWall, cx, cy, R, uf, un, lab, dtm);
    end

    % ---- time course ---------------------------------------------------------------
    binS = 300;
    e = floor(t(1) / binS) * binS:binS:ceil(t(end) / binS) * binS;
    nb = numel(e) - 1; NW = nan(nb, nA); CW = NW;
    for kb = 1:nb
        m = t >= e(kb) & t < e(kb + 1);
        for a = 1:nA
            v = m & isfinite(r(:, a));
            if sum(v) >= 20, NW(kb, a) = 100 * mean(near(v, a)); end
            dd = dirn(m, a);
            if sum(dd ~= 0) >= 20, CW(kb, a) = 100 * mean(dd(dd ~= 0) == 1); end
        end
    end
    tb = (e(1:end - 1) + binS / 2)';
    TT = array2table([tb / 3600, NW, CW], 'VariableNames', ...
                     [{'hour'}, strcat('nearWallPct_', lab), strcat('clockwisePct_', lab)]);

    % ---- output ----------------------------------------------------------------------
    W.arena = [cx cy R]; W.perAnimal = TA; W.direction = TG; W.restPlaces = TR; W.timecourse = TT;
    W.restSpotShifts = TS; W.periods = perTab; W.periodNames = perName; W.light = LW; W.novelObject = NO;
    W.options = opt;
    W.sample = struct('t', t, 'dWall', dWall, 'theta', th, 'omega', omega, 'near', near, 'dir', dirn, ...
                      'ph', ph, 'resting', resting, 'moving', moving, ...
                      'xn', single((X - cx) / R), 'yn', single((Y - cy) / R));   % positions in jar radii
    W.labels = lab; W.unit = un; W.wallMm = opt.WallMm; W.nShuffle = opt.NShuffle;
    W.sizeMm = nan(1, nA);                                        % median body size per animal (identity check)
    if isfield(A, 'sizes') && istable(A.sizes) && height(A.sizes) > 0
        for a = 1:nA
            v = A.sizes.sizePx(strcmp(A.sizes.animal, lab{a})) * uf;
            if ~isempty(v), W.sizeMm(a) = median(v); end
        end
    end
    out = opt.OutFile;
    if isempty(out)
        out = fullfile(pwd, 'sleap_wall.xlsx');
        if isfield(A.options, 'OutFile') && ~isempty(A.options.OutFile)
            [d0, n0] = fileparts(A.options.OutFile); out = fullfile(d0, [n0 '_wall.xlsx']);
        end
    end
    try
        writetable(TA, out, 'Sheet', 'per animal');
        if ~isempty(TG), writetable(TG, out, 'Sheet', 'direction agreement'); end
        if ~isempty(TR), writetable(TR, out, 'Sheet', 'rest places'); end
        writetable(TT, out, 'Sheet', 'time course');
        if ~isempty(rowsS), writetable(TS, out, 'Sheet', 'rest spot shifts'); end
        if ~isempty(LW), writetable(LW.profiles, out, 'Sheet', 'light by angle'); end
        if ~isempty(NO), writetable(NO.table, out, 'Sheet', 'novel object'); writetable(NO.timecourse, out, 'Sheet', 'object timecourse'); end
        fprintf('\nSaved %s\n', out);
    catch err
        fprintf('\nCould not write %s: %s\n', out, err.message);
    end

    if opt.Plot
        plotWall(A, W, X, Y, ph, near, resting, dWall, th, NW, CW, tb, uf, un, opt, lab);
        plotSpots(A, X, Y, th, resting & near, perId, perTab, perName, Zp, cx, cy, R, lab);
        if ~isempty(LW), plotLight(LW, cx, cy, R, toPx(opt.WallMm)); end
        if ~isempty(NO), plotNovel(NO, X, Y, cx, cy, R, lab, un); end
    end
end


% =========================================================================
function [cx, cy, R, Rpath] = fitWall(x, y)
% Wall = outer edge of the dense ring of positions (see help). Rpath = the
% ring's peak (where the animals' centres usually are).
    ok = isfinite(x) & isfinite(y); x = x(ok); y = y(ok);
    if numel(x) > 600000, i = round(linspace(1, numel(x), 600000)); x = x(i); y = y(i); end
    xs = sort(x); ys = sort(y); q = @(v, p) v(max(1, round(p * numel(v))));
    cx = (q(xs, 0.01) + q(xs, 0.99)) / 2; cy = (q(ys, 0.01) + q(ys, 0.99)) / 2;
    g = exp(-(-6:6) .^ 2 / (2 * 2 ^ 2)); g = g / sum(g);
    for it = 1:4
        a = atan2(y - cy, x - cx); r = hypot(x - cx, y - cy);
        rmax = ceil(q(sort(r), 0.999)) + 5;
        sec = min(72, floor((a + pi) / (2 * pi) * 72) + 1);
        ex = []; ey = []; px = []; py = [];
        for s = 1:72
            m = sec == s;
            if sum(m) < 200, continue; end
            h = accumarray(min(rmax, floor(r(m)) + 1), 1, [rmax 1])';
            h = conv(h, g, 'same');
            [pk, ip] = max(h);
            ie = find(h(ip:end) < 0.2 * pk, 1);
            if isempty(ie), continue; end
            re = ip + ie - 2; rp = ip - 1;
            am = angle(mean(exp(1i * a(m))));
            ex(end + 1) = cx + re * cos(am); ey(end + 1) = cy + re * sin(am); %#ok<AGROW>
            px(end + 1) = cx + rp * cos(am); py(end + 1) = cy + rp * sin(am); %#ok<AGROW>
        end
        [cx, cy, R] = kasa(ex, ey);
    end
    [~, ~, Rpath] = kasa(px, py);
end


function [cx, cy, R] = kasa(px, py)
    Am = [px(:), py(:), ones(numel(px), 1)];
    sol = Am \ (px(:) .^ 2 + py(:) .^ 2);
    cx = sol(1) / 2; cy = sol(2) / 2; R = sqrt(sol(3) + cx ^ 2 + cy ^ 2);
end


function u = unwrapNan(a)
% unwrap angles, restarting after gaps
    u = a; ok = isfinite(a);
    if ~any(ok), return; end
    d = [0; diff(a)]; d(~isfinite(d)) = 0;
    d = d - 2 * pi * round(d / (2 * pi));
    first = find(ok, 1);
    c = cumsum(d); u = a(first) + c - c(first);
    u(~ok) = NaN;
end


function [n, segs] = reversals(d, m, t, minS)
% number of changes of circling direction where each direction is held for
% >= minS (zeros = not circling are skipped; a long pause does not break it)
    d = d(:); d(~m) = 0;
    idx = find(d ~= 0);
    n = 0; segs = [];
    if isempty(idx), return; end
    % runs of equal direction among circling samples (gaps < 30 s allowed)
    run0 = idx(1); cur = d(idx(1)); runs = [];
    for q = 2:numel(idx)
        if d(idx(q)) ~= cur || t(idx(q)) - t(idx(q - 1)) > 30
            runs(end + 1, :) = [cur, t(run0), t(idx(q - 1))]; %#ok<AGROW>
            run0 = idx(q); cur = d(idx(q));
        end
    end
    runs(end + 1, :) = [cur, t(run0), t(idx(end))];
    runs = runs(runs(:, 3) - runs(:, 2) >= minS, :);
    if size(runs, 1) < 2, return; end
    n = sum(diff(runs(:, 1)) ~= 0);
    segs = runs;
end


function g = agreement(D)
% share of samples (with >= 2 animals circling) where all circle the same way
    nz = sum(D ~= 0, 2); s = sum(D, 2);
    m = nz >= 2;
    g = mean(abs(s(m)) == nz(m));
    if isempty(g) || ~any(m), g = NaN; end
end


function p = signTest(d)
    d = d(d ~= 0 & isfinite(d)); n = numel(d);
    if n == 0, p = NaN; return; end
    k = min(sum(d > 0), sum(d < 0));
    p = 0;
    for i = 0:k, p = p + nchoosek(n, i); end
    p = min(1, 2 * p / 2 ^ n);
end


function d = rad2deg_(r)
    d = r * 180 / pi;
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


% =========================================================================
function plotWall(A, W, X, Y, ph, near, resting, dWall, th, NW, CW, tb, uf, un, opt, lab)
    cx = W.arena(1); cy = W.arena(2); R = W.arena(3); nA = numel(lab);
    f = figure('Color', 'w', 'Name', 'Wall following', 'Position', [60 40 1350 900]);
    img = [];
    try
        v = VideoReader(A.firstVideo); img = read(v, 1);
        if size(img, 3) == 3, img = img(:, :, 1); end
    catch
    end
    phName = {'dark', 'light'}; ang = linspace(0, 2 * pi, 200);
    % 1-2 occupancy maps
    ed = linspace(-1.05 * R, 1.05 * R, 90);
    for phs = [1 0]
        set(0, 'CurrentFigure', f); subplot(2, 3, 2 - phs, 'Parent', f);
        m = repmat(ph == phs, 1, nA) & isfinite(X);
        H = hist2_(X(m) - cx, Y(m) - cy, ed);
        imagesc(ed + cx, ed + cy, log10(H' / max(sum(H(:)), 1) + 1e-6)); axis image; hold on
        plot(cx + R * cos(ang), cy + R * sin(ang), 'w-', 'LineWidth', 1);
        plot(cx + (R - opt.WallMm / uf) * cos(ang), cy + (R - opt.WallMm / uf) * sin(ang), 'w:', 'LineWidth', 1);
        colormap(gca, hot); caxis([-5 max(-2, log10(max(H(:)) / max(sum(H(:)), 1)))]);
        title(sprintf('%s: positions (log density)', phName{phs + 1}));
        set(gca, 'XTick', [], 'YTick', []);
    end
    % 3 arena check on the video image
    set(0, 'CurrentFigure', f); subplot(2, 3, 3, 'Parent', f);
    if ~isempty(img), imshow(img, []); hold on; else, hold on; set(gca, 'YDir', 'reverse'); axis image; end
    plot(cx + R * cos(ang), cy + R * sin(ang), 'c-', 'LineWidth', 1.5);
    plot(cx + (R - opt.WallMm / uf) * cos(ang), cy + (R - opt.WallMm / uf) * sin(ang), 'c:', 'LineWidth', 1);
    title(sprintf('wall fit (solid) and %g-%s band (dotted)', opt.WallMm, un));
    % 4 distance from the wall, moving vs resting, light vs dark
    set(0, 'CurrentFigure', f); subplot(2, 3, 4, 'Parent', f); hold on
    cols = {[0.1 0.3 0.8], [0.9 0.6 0.1]}; hh = []; lg = {};
    edd = linspace(0, R * uf, 50);
    for phs = [0 1]
        for st = 1:2
            if st == 1, m = repmat(ph == phs, 1, nA) & resting; ls = '-'; sn = 'resting';
            else, m = repmat(ph == phs, 1, nA) & ~resting & isfinite(dWall); ls = '--'; sn = 'moving'; end
            v = dWall(m);
            if isempty(v), continue; end
            c = histc_(v, edd);
            hh(end + 1) = plot((edd(1:end - 1) + edd(2:end)) / 2, c / sum(c), ls, 'Color', cols{phs + 1}, 'LineWidth', 1.5); %#ok<AGROW>
            lg{end + 1} = sprintf('%s, %s', phName{phs + 1}, sn); %#ok<AGROW>
        end
    end
    set(gca, 'YScale', 'log'); xlim([0 R * uf]);
    xlabel(sprintf('distance from the wall (%s; %.0f = jar centre)', un, R * uf)); ylabel('fraction of time (gaps = none)');
    legend(hh, lg, 'Location', 'northeast'); title('Distance from the wall'); box on
    % 5 near-wall % over time
    set(0, 'CurrentFigure', f); subplot(2, 3, 5, 'Parent', f); hold on
    dk = A.phaseV(:)' == 0; d = diff([0 dk 0]); s0 = find(d == 1); e0 = find(d == -1) - 1;
    for q = 1:numel(s0)
        x0 = A.phaseT(s0(q)) / 3600; x1 = A.phaseT(min(e0(q) + 1, numel(A.phaseT))) / 3600;
        patch([x0 x1 x1 x0], [0 0 100 100], [0.85 0.85 0.92], 'EdgeColor', 'none');
    end
    col = lines(nA);
    for a = 1:nA, plot(tb / 3600, NW(:, a), '-', 'Color', [col(a, :) 0.6]); end
    plot(tb / 3600, meanNan(NW, 2), 'k-', 'LineWidth', 2);
    ylim([0 100]); xlabel('hours from session start (shaded = dark)'); ylabel(sprintf('%% time within %g %s of the wall', opt.WallMm, un));
    title('Wall following over time (5-min bins)'); box on
    % 6 circling direction per animal over time
    set(0, 'CurrentFigure', f); subplot(2, 3, 6, 'Parent', f);
    h = imagesc(tb / 3600, 1:nA, CW'); set(h, 'AlphaData', isfinite(CW'));
    set(gca, 'YDir', 'normal', 'YTick', 1:nA, 'YTickLabel', lab, 'TickLabelInterpreter', 'none');
    cm = [linspace(0.1, 1, 32)', linspace(0.3, 1, 32)', ones(32, 1); ones(32, 1), linspace(1, 0.3, 32)', linspace(1, 0.1, 32)'];
    colormap(gca, cm); caxis([0 100]); cb = colorbar; ylabel(cb, '% clockwise (red) / counterclockwise (blue)');
    xlabel('hours from session start'); title('Circling direction (5-min bins)');
end


function H = hist2_(x, y, ed)
    n = numel(ed) - 1; H = zeros(n);
    ix = floor((x - ed(1)) / (ed(2) - ed(1))) + 1; iy = floor((y - ed(1)) / (ed(2) - ed(1))) + 1;
    ok = ix >= 1 & ix <= n & iy >= 1 & iy <= n;
    H = accumarray([ix(ok), iy(ok)], 1, [n n]);
end


function c = histc_(v, ed)
    c = zeros(1, numel(ed) - 1);
    for i = 1:numel(ed) - 1, c(i) = sum(v >= ed(i) & v < ed(i + 1)); end
end


function m = meanNan(x, dim)
    v = isfinite(x); x(~v) = 0;
    m = sum(x, dim) ./ sum(v, dim); m(sum(v, dim) == 0) = NaN;
end



% =========================================================================
% rest spots per period
% =========================================================================
function [perId, perTab] = periods(t, ph, sw, gapS)
% period index per sample: split at light switches and at tracking gaps
    cut = false(size(t));
    if ~isempty(sw)
        for q = 1:size(sw, 1), i = find(t >= sw(q, 1), 1); if ~isempty(i), cut(i) = true; end, end
    end
    cut(2:end) = cut(2:end) | diff(t) > gapS;
    perId = cumsum(cut) + 1 - cut(1);
    % drop tiny periods (< 10 min) by merging them into nothing (id 0)
    perTab = zeros(0, 3); newId = zeros(size(perId));
    for q = unique(perId)'
        m = perId == q;
        if t(find(m, 1, 'last')) - t(find(m, 1)) < 600, continue; end
        perTab(end + 1, :) = [t(find(m, 1)), t(find(m, 1, 'last')), mode(ph(m))]; %#ok<AGROW>
        newId(m) = size(perTab, 1);
    end
    perId = newId;
end


function [sh, p] = spotShift(th, use, perId, q1, q2, blk, nShuf)
% Shift (deg) between the mean rest directions of two periods. The test
% statistic is the distance between the two mean vectors (accounts for how
% concentrated each spot is; works for any shift up to 180 deg); p from
% shuffling whole blocks of time between the two periods.
    m1 = use & perId == q1; m2 = use & perId == q2;
    z = exp(1i * th);
    b1 = unique(blk(m1)); b2 = unique(blk(m2));
    nb = numel(b1) + numel(b2);
    sums = zeros(nb, 1); cnts = zeros(nb, 1);
    for k = 1:numel(b1), mk = m1 & blk == b1(k); sums(k) = sum(z(mk)); cnts(k) = sum(mk); end
    for k = 1:numel(b2), mk = m2 & blk == b2(k); sums(numel(b1) + k) = sum(z(mk)); cnts(numel(b1) + k) = sum(mk); end
    n1 = numel(b1);
    g1 = 1:n1; g2 = n1 + 1:nb;
    sh = abs(angle(sum(sums(g1)) / sum(sums(g2)))) * 180 / pi;
    obs = abs(sum(sums(g1)) / sum(cnts(g1)) - sum(sums(g2)) / sum(cnts(g2)));
    if nb < 4, p = NaN; return; end
    cnt = 0;
    for s = 1:nShuf
        o = randperm(nb); a = o(1:n1); b = o(n1 + 1:end);
        d = abs(sum(sums(a)) / max(sum(cnts(a)), 1) - sum(sums(b)) / max(sum(cnts(b)), 1));
        cnt = cnt + (d >= obs);
    end
    p = (1 + cnt) / (1 + nShuf);
end


function plotSpots(A, X, Y, th, use, perId, perTab, perName, Zp, cx, cy, R, lab)
% every command names its figure / axes, so clicking another figure while
% this one is drawn does not send the panels there
    nA = numel(lab); nP = size(perTab, 1);
    f = figure('Color', 'w', 'Name', 'Rest spots per period', 'Position', [80 60 1300 800]);
    img = [];
    try
        v = VideoReader(A.firstVideo); img = read(v, 1);
        if size(img, 3) == 3, img = img(:, :, 1); end
    catch
    end
    % period colours: light periods warm, dark periods cool
    pc = zeros(nP, 3); nl = sum(perTab(:, 3) == 1); nd = nP - nl; il = 0; id = 0;
    for q = 1:nP
        if perTab(q, 3) == 1, il = il + 1; pc(q, :) = [0.95 0.55 - 0.35 * (il - 1) / max(1, nl - 1) 0.05];
        else, id = id + 1; pc(q, :) = [0.05 0.35 + 0.45 * (id - 1) / max(1, nd - 1) 0.85]; end
    end
    nc = ceil(nA / 2); ang = linspace(0, 2 * pi, 200);
    for a = 1:nA
        ax = subplot(2, nc, a, 'Parent', f);
        if ~isempty(img)
            imshow(img, [], 'Parent', ax);
        else
            set(ax, 'YDir', 'reverse'); axis(ax, 'image');
        end
        hold(ax, 'on');
        hh = []; lg = {};
        for q = 1:nP
            m = use(:, a) & perId == q;
            if ~any(m), continue; end
            i = find(m); i = i(round(linspace(1, numel(i), min(numel(i), 1500))));
            hh(end + 1) = plot(ax, X(i, a), Y(i, a), '.', 'Color', pc(q, :), 'MarkerSize', 5); %#ok<AGROW>
            lg{end + 1} = perName{q}; %#ok<AGROW>
        end
        for q = 1:nP                                             % arrows on top: preferred spot, length = R
            if isfinite(Zp(a, q))
                zq = Zp(a, q);
                plot(ax, cx + [0 real(zq)] * R, cy + [0 imag(zq)] * R, '-', 'Color', 'k', 'LineWidth', 5);
                plot(ax, cx + [0 real(zq)] * R, cy + [0 imag(zq)] * R, '-', 'Color', pc(q, :), 'LineWidth', 3);
            end
        end
        plot(ax, cx + R * cos(ang), cy + R * sin(ang), 'w:');
        xlim(ax, cx + [-1.1 1.1] * R); ylim(ax, cy + [-1.1 1.1] * R);
        title(ax, lab{a}, 'Interpreter', 'none');
        if a == 1 && ~isempty(hh), hL = hh; lgL = lg; end
    end
    % one legend for all panels, at the bottom of the figure, so that every panel keeps the same size
    if exist('hL', 'var')
        lgd = legend(hL, lgL, 'Orientation', 'horizontal', 'Location', 'none');
        lgd.Units = 'normalized'; p = lgd.Position;
        lgd.Position = [0.5 - p(3) / 2, 0.01, p(3), p(4)];
    end
end



% =========================================================================
% light along the wall
% =========================================================================
function LW = lightAlongWall(A, t, ph, th, near, resting, moving, X, cx, cy, R, band, opt, lab)
    nS = 72; edS = linspace(-pi, pi, nS + 1); ctr = (edS(1:end - 1) + edS(2:end)) / 2;
    sec = @(a) min(nS, max(1, floor((a + pi) / (2 * pi) * nS) + 1));
    LW = [];
    % mean frames per phase
    Mimg = cell(1, 2); nUsed = [0 0];
    for phs = [0 1]
        tt = t(ph == phs);
        if numel(tt) < 10, continue; end
        pick = tt(round(linspace(1, numel(tt), opt.LightFrames)));
        acc = []; n = 0;
        for q = 1:numel(pick)
            k = find(A.videoStart <= pick(q), 1, 'last');
            if isempty(k), continue; end
            fr = min(A.videoFrames(k), max(1, round((pick(q) - A.videoStart(k)) * A.videoFps(k)) + 1));
            try
                img = readFrameSafe(A.videos{k}, fr);
            catch
                continue
            end
            img = double(img(:, :, 1));
            if isempty(acc), acc = img; else, acc = acc + img; end
            n = n + 1;
        end
        if n > 0, Mimg{phs + 1} = acc / n; nUsed(phs + 1) = n; end
    end
    if any(nUsed == 0)
        fprintf('\n  (Light along the wall: could not read frames from both phases.)\n'); return
    end
    Md = Mimg{1}; Ml = Mimg{2}; Vis = Ml - Md;
    [H, Wd] = size(Md); [gx, gy] = meshgrid(1:Wd, 1:H);
    gr = hypot(gx - cx, gy - cy); ga = atan2(gy - cy, gx - cx);
    inBand = gr <= R & gr >= R - band;
    gs = sec(ga(inBand));
    bL = accumarray(gs, Ml(inBand), [nS 1], @mean)'; bD = accumarray(gs, Md(inBand), [nS 1], @mean)';
    bV = accumarray(gs, Vis(inBand), [nS 1], @mean)';
    % animals by angle (pooled), per phase: resting at the wall, moving at the wall
    occ = zeros(4, nS); nmA = {'rest dark', 'rest light', 'swim dark', 'swim light'};
    for phs = [0 1]
        mr = repmat(ph == phs, 1, size(th, 2)) & resting & near;
        mm = repmat(ph == phs, 1, size(th, 2)) & moving & near;
        occ(phs + 1, :) = accumarray(sec(th(mr)), 1, [nS 1])';
        occ(phs + 3, :) = accumarray(sec(th(mm)), 1, [nS 1])';
    end
    occ = occ ./ max(sum(occ, 2), 1) * 100;                       % % of that state's time per 5-deg sector
    % tracking control: track losses (position present -> missing) per sector,
    % relative to time spent there
    lossRate = zeros(1, nS);
    tim = accumarray(sec(th(isfinite(th))), 1, [nS 1])';
    lost = false(size(X)); lost(1:end - 1, :) = isfinite(X(1:end - 1, :)) & ~isfinite(X(2:end, :));
    lc = accumarray(sec(th(lost)), 1, [nS 1])';
    lossRate = 1000 * lc ./ max(tim, 1);                           % losses per 1000 samples in that sector
    fprintf('\n  LIGHT ALONG THE WALL (%d light and %d dark frames averaged; brightness in the %g-px wall band)\n', ...
            nUsed(2), nUsed(1), band);
    fprintf('    brightness along the wall: light %.0f-%.0f, dark %.0f-%.0f, visible part (light - dark) %.0f-%.0f\n', ...
            min(bL), max(bL), min(bD), max(bD), min(bV), max(bV));
    [~, iL] = max(bV); [~, iD] = max(bD);
    fprintf('    brightest wall sector: visible light at %3.0f deg, infrared (dark frames) at %3.0f deg\n', ...
            mod(ctr(iL) * 180 / pi, 360), mod(ctr(iD) * 180 / pi, 360));
    rows = {};
    tests = {1, bD, 'rest dark  vs infrared (dark frames)'; 2, bV, 'rest light vs visible light'; ...
             2, bL, 'rest light vs total brightness (light frames)'; 3, bD, 'swim dark  vs infrared'; ...
             4, bV, 'swim light vs visible light'};
    for q = 1:size(tests, 1)
        o = occ(tests{q, 1}, :); b = tests{q, 2};
        [rr, pp] = rotCorr(o, b, opt.NShuffle);
        fprintf('    %-46s r = %+.2f (p = %.3f, rotation test)\n', tests{q, 3}, rr, pp);
        rows(end + 1, :) = {tests{q, 3}, rr, pp}; %#ok<AGROW>
    end
    [rl, pl] = rotCorr(lossRate, bL, opt.NShuffle);
    [rd, pd] = rotCorr(lossRate, bD, opt.NShuffle);
    fprintf(['    tracking control: track losses per sector vs brightness r = %+.2f (light frames, p = %.3f), ', ...
             '%+.2f (dark frames, p = %.3f)\n'], rl, pl, rd, pd);
    fprintf(['    (a positive r = more time where it is brighter. If track losses also rise with brightness, ', ...
             'apparent avoidance of bright sectors may partly be lost tracks.)\n']);
    LW.meanDark = Md; LW.meanLight = Ml; LW.visible = Vis;
    LW.angleDeg = mod(ctr * 180 / pi, 360);
    LW.profiles = array2table([mod(ctr' * 180 / pi, 360), bL', bD', bV', occ', lossRate'], 'VariableNames', ...
        {'angleDeg', 'brightLight', 'brightDark', 'visible', 'restDarkPct', 'restLightPct', 'swimDarkPct', ...
         'swimLightPct', 'trackLossPer1000'});
    LW.tests = mkT(rows, 'VariableNames', {'comparison', 'r', 'p'});
    LW.ctr = ctr; LW.bL = bL; LW.bD = bD; LW.bV = bV; LW.occ = occ; LW.occNames = nmA; LW.loss = lossRate;
end


function [r, p] = rotCorr(o, b, nShuf)
% correlation of two circular profiles; null = the first rotated by a
% random number of sectors (keeps its smoothness)
    c = @(u, v) sum((u - mean(u)) .* (v - mean(v))) / sqrt(sum((u - mean(u)) .^ 2) * sum((v - mean(v)) .^ 2));
    r = c(o, b); n = numel(o); cnt = 0;
    for s = 1:nShuf
        cnt = cnt + (abs(c(circshift(o, randi(n - 1)), b)) >= abs(r));
    end
    p = (1 + cnt) / (1 + nShuf);
end


function plotLight(LW, cx, cy, R, band)
    f = figure('Color', 'w', 'Name', 'Light along the wall', 'Position', [90 50 1350 850]);
    ang = linspace(0, 2 * pi, 200);
    imgs = {LW.meanLight, LW.meanDark, LW.visible};
    tt = {'light phase (mean frame)', 'dark phase (mean frame: infrared only)', 'visible light = light - dark'};
    for k = 1:3
        ax = subplot(2, 3, k, 'Parent', f);
        imagesc(ax, imgs{k}); axis(ax, 'image'); colormap(ax, gray); colorbar(ax); hold(ax, 'on');
        plot(ax, cx + R * cos(ang), cy + R * sin(ang), 'c-');
        plot(ax, cx + (R - band) * cos(ang), cy + (R - band) * sin(ang), 'c:');
        set(ax, 'XTick', [], 'YTick', []); title(ax, tt{k});
    end
    x = LW.angleDeg; [x, o] = sort(x);
    z = @(v) (v - mean(v)) / max(std(v), eps);
    ax = subplot(2, 3, 4, 'Parent', f); hold(ax, 'on');
    plot(ax, x, z(LW.bV(o)), 'Color', [0.9 0.6 0.1], 'LineWidth', 2);
    plot(ax, x, z(LW.occ(2, o)), 'k-', 'LineWidth', 1.5);
    plot(ax, x, z(LW.occ(4, o)), 'k:', 'LineWidth', 1.2);
    xlim(ax, [0 360]); xlabel(ax, 'angle around the jar (deg; 0 = right, 90 = down in the image)');
    ylabel(ax, 'z-score'); legend(ax, {'visible light', 'resting (light phase)', 'swimming (light phase)'}, 'Location', 'best');
    title(ax, 'Light phase'); box(ax, 'on');
    ax = subplot(2, 3, 5, 'Parent', f); hold(ax, 'on');
    plot(ax, x, z(LW.bD(o)), 'Color', [0.1 0.3 0.8], 'LineWidth', 2);
    plot(ax, x, z(LW.occ(1, o)), 'k-', 'LineWidth', 1.5);
    plot(ax, x, z(LW.occ(3, o)), 'k:', 'LineWidth', 1.2);
    xlim(ax, [0 360]); xlabel(ax, 'angle around the jar (deg)'); ylabel(ax, 'z-score');
    legend(ax, {'infrared (dark frames)', 'resting (dark phase)', 'swimming (dark phase)'}, 'Location', 'best');
    title(ax, 'Dark phase'); box(ax, 'on');
    ax = subplot(2, 3, 6, 'Parent', f); hold(ax, 'on');
    plot(ax, x, z(LW.loss(o)), 'r-', 'LineWidth', 1.5);
    plot(ax, x, z(LW.bL(o)), 'Color', [0.5 0.5 0.5], 'LineWidth', 1.5);
    xlim(ax, [0 360]); xlabel(ax, 'angle around the jar (deg)'); ylabel(ax, 'z-score');
    legend(ax, {'track losses per time there', 'brightness (light frames)'}, 'Location', 'best');
    title(ax, 'Tracking control'); box(ax, 'on');
end



% =========================================================================
% novel object
% =========================================================================
function NO = novelObject(A, opt, t, ph, X, Y, rest, spd, near, dWall, cx, cy, R, uf, un, lab, dtm)
    nA = numel(lab); NO = [];
    ts = splitTime(opt.SplitAt, A.options);
    settle = opt.SettleMin * 60;
    lightOK = ph == 1;
    bef = lightOK & t < ts;
    aft = lightOK & t >= ts + settle;
    if sum(bef) * dtm < 1800 || sum(aft) * dtm < 1800
        fprintf('\n  NOVEL OBJECT: less than 30 min of light-phase tracking before (%.0f min) or after (%.0f min); skipped.\n', ...
                sum(bef) * dtm / 60, sum(aft) * dtm / 60);
        return
    end
    % where is the object?
    obj = opt.ObjectXY; how = 'given';
    if isempty(obj) || ischar(obj)
        [obj, Dimg] = findObject(A, t(bef), t(aft), cx, cy, R, ischar(obj));
        how = ternary(ischar(opt.ObjectXY), 'clicked', 'found from the frame difference');
    else
        Dimg = [];
    end
    if isempty(obj) || any(~isfinite(obj))
        fprintf('\n  NOVEL OBJECT: object not found; give ''ObjectXY'', [x y r] or ''click''.\n'); return
    end
    zone = obj(3) + opt.ObjectZoneMm / uf;
    inZone = hypot(X - obj(1), Y - obj(2)) <= zone & isfinite(X);
    thObj = atan2(obj(2) - cy, obj(1) - cx); halfW = opt.ObjectSectorDeg / 2 * pi / 180;
    inSector = abs(angle(exp(1i * (atan2(Y - cy, X - cx) - thObj)))) <= halfW & near;
    secChance = 100 * opt.ObjectSectorDeg / 360;
    zoneShare = 100 * (zone ^ 2 - obj(3) ^ 2) / (R ^ 2);              % chance level (area share)
    fprintf(['\n  NOVEL OBJECT (split at %s; after = from %g min later; light phase only)\n', ...
             '    object (%s): centre (%.0f, %.0f) px, radius %.1f %s, %.1f %s from the wall; zone = within %g %s of its edge ', ...
             '(%.1f%% of the jar area)\n'], clockS(ts, A.options), opt.SettleMin, how, obj(1), obj(2), obj(3) * uf, un, ...
            (R - hypot(obj(1) - cx, obj(2) - cy)) * uf, un, opt.ObjectZoneMm, un, zoneShare);
    fprintf('    before: %.1f h, after: %.1f h\n', sum(bef) * dtm / 3600, sum(aft) * dtm / 3600);
    % drift control: first vs second half of "before"
    tb = t(bef); mid = (tb(1) + tb(end)) / 2;
    b1 = bef & t < mid; b2 = bef & t >= mid;
    mets = {'rest %', 'mean speed', 'near wall %', 'centre crossings /h', 'in object zone %', 'resting in object zone %', ...
            'wall time next to object %', 'wall rest next to object %'};
    V = nan(nA, numel(mets), 4);                       % animal x metric x [before, after, before1, before2]
    masks = {bef, aft, b1, b2};
    for a = 1:nA
        for w = 1:4
            m = masks{w} & isfinite(spd(:, a));
            if sum(m) * dtm < 600, continue; end
            hrs = sum(m) * dtm / 3600;
            cen = m & dWall(:, a) > 15;
            mw = m & near(:, a); mr = mw & rest(:, a);
            V(a, :, w) = [100 * mean(rest(m, a)), uf * mean(spd(m, a)), 100 * mean(near(m, a)), ...
                          sum(diff([0; cen]) == 1) / hrs, 100 * mean(inZone(m, a)), ...
                          100 * sum(inZone(m, a) & rest(m, a)) / max(1, sum(rest(m, a))), ...
                          100 * sum(inSector(mw, a)) / max(1, sum(mw)), 100 * sum(inSector(mr, a)) / max(1, sum(mr))];
        end
    end
    fprintf('    %-26s %12s %12s %16s | %s\n', 'measure (mean of animals)', 'before', 'after', 'up in (sign p)', ...
            'drift control: 1st vs 2nd half of before');
    rows = {};
    for q = 1:numel(mets)
        b = V(:, q, 1); a2 = V(:, q, 2); d = a2 - b; ok = isfinite(d);
        c1 = V(:, q, 3); c2 = V(:, q, 4); dc = c2 - c1; okc = isfinite(dc);
        fprintf('    %-26s %12.2f %12.2f %9d of %d (%.2g) | %.2f -> %.2f\n', mets{q}, mean(b(ok)), mean(a2(ok)), ...
                sum(d(ok) > 0), sum(ok), signTest(d(ok)), mean(c1(okc)), mean(c2(okc)));
        for an = 1:nA
            rows(end + 1, :) = {lab{an}, mets{q}, V(an, q, 1), V(an, q, 2), V(an, q, 3), V(an, q, 4)}; %#ok<AGROW>
        end
    end
    zb = V(:, 5, 1); za = V(:, 5, 2);
    fprintf(['    object zone: chance (share of the jar area) %.1f%%. after/before %.2f (>1 = animals seek the object, ', ...
             '<1 = avoid it; the spot itself is controlled by "before")\n'], zoneShare, mean(za, 'omitnan') / max(mean(zb, 'omitnan'), eps));
    fprintf('    per animal in zone, before -> after: %s\n', strjoin(arrayfun(@(k) sprintf('%s %.1f -> %.1f%%', lab{k}, zb(k), za(k)), ...
            1:nA, 'UniformOutput', false), '; '));
    sb = V(:, 7, 1); sa = V(:, 7, 2);
    fprintf(['    wall next to the object (%g deg, %.0f deg in the image): chance %.1f%% of wall time; ', ...
             'before %.1f%%, after %.1f%% (after/before %.2f)\n'], opt.ObjectSectorDeg, mod(thObj * 180 / pi, 360), ...
            secChance, mean(sb, 'omitnan'), mean(sa, 'omitnan'), mean(sa, 'omitnan') / max(mean(sb, 'omitnan'), eps));
    if mean(sb, 'omitnan') < 0.5 * secChance
        fprintf(['    NOTE: already before the object, animals used this stretch of wall less than chance; ', ...
                 'check the video for something there before (or for poor tracking at that spot).\n']);
    end
    if nA < 6, fprintf('    (with %d animals a sign test cannot reach p < 0.05; read the direction and the drift control)\n', nA); end
    % time course around the split: 10-min bins
    binS = 600; e = (floor((t(1) - ts) / binS):ceil((t(end) - ts) / binS)) * binS + ts;
    nb = numel(e) - 1; TCr = nan(nb, nA); TCz = TCr; TCs = TCr;
    for k = 1:nb
        m = t >= e(k) & t < e(k + 1) & lightOK;
        for a = 1:nA
            v = m & isfinite(spd(:, a));
            if sum(v) * dtm >= 120
                TCr(k, a) = 100 * mean(rest(v, a)); TCz(k, a) = 100 * mean(inZone(v, a));
                vw = v & near(:, a);
                if any(vw), TCs(k, a) = 100 * mean(inSector(vw, a)); end
            end
        end
    end
    tc = ((e(1:end - 1) + e(2:end)) / 2 - ts)' / 60;
    NO.split = ts; NO.object = obj; NO.zonePx = zone; NO.zoneChance = zoneShare; NO.diffImage = Dimg;
    NO.values = V; NO.metrics = mets;
    NO.table = mkT(rows, 'VariableNames', {'animal', 'measure', 'before', 'after', 'before1stHalf', 'before2ndHalf'});
    NO.timecourse = array2table([tc, TCr, TCz, TCs], 'VariableNames', [{'minFromSplit'}, strcat('restPct_', lab), ...
                                strcat('zonePct_', lab), strcat('wallNextToObjectPct_', lab)]);
    NO.tc = tc; NO.TCr = TCr; NO.TCz = TCz; NO.TCs = TCs; NO.secChance = secChance; NO.thObj = thObj; NO.halfW = halfW; NO.bef = bef; NO.aft = aft; NO.settle = opt.SettleMin;
end


function ts = splitTime(v, Aopt)
% seconds from the session start
    if isnumeric(v), ts = v * 3600; return; end
    t0 = Aopt.StartTime;
    if ~isnumeric(t0) || isnan(t0)
        error('sleapWall:split', 'A clock time in ''SplitAt'' needs a StartTime in sleapIndividuals; or give hours.');
    end
    x = sscanf(strrep(char(v), '.', ':'), '%d:%d:%d'); x(end + 1:3) = 0;
    sec = x(1) * 3600 + x(2) * 60 + x(3);
    ts = sec - (t0 - floor(t0)) * 86400;
    if ts < 0, ts = ts + 86400; end
end


function s = clockS(ts, Aopt)
    t0 = Aopt.StartTime;
    if isnumeric(t0) && ~isnan(t0), s = datestr(t0 + ts / 86400, 'HH:MM'); else, s = sprintf('%.2f h', ts / 3600); end
end


function [obj, D] = findObject(A, tb, ta, cx, cy, R, doClick)
% Mean of 20 frames before and after; the object = the largest region that
% got clearly darker inside the jar (or a click on the 'after' image).
    obj = []; D = [];
    M = cell(1, 2); tt = {tb, ta};
    for w = 1:2
        pick = tt{w}(round(linspace(1, numel(tt{w}), 20)));
        acc = []; n = 0;
        for q = 1:numel(pick)
            k = find(A.videoStart <= pick(q), 1, 'last');
            fr = min(A.videoFrames(k), max(1, round((pick(q) - A.videoStart(k)) * A.videoFps(k)) + 1));
            try, img = double(readFrameSafe(A.videos{k}, fr)); catch, continue; end
            img = img(:, :, 1); img = img / median(img(:));             % brightness-normalised
            if isempty(acc), acc = img; else, acc = acc + img; end
            n = n + 1;
        end
        if n == 0, return; end
        M{w} = acc / n;
    end
    D = M{2} - M{1};
    [H, Wd] = size(D); [gx, gy] = meshgrid(1:Wd, 1:H);
    inJar = hypot(gx - cx, gy - cy) <= 1.05 * R;
    if doClick
        f = figure('Color', 'w', 'Name', 'Click the object');
        imagesc(M{2}); axis image; colormap gray; hold on
        title('Click the centre of the object, then a point on its edge');
        [x, y] = ginput(2); close(f);
        obj = [x(1), y(1), hypot(x(2) - x(1), y(2) - y(1))]; return
    end
    Ds = D; Ds(~inJar) = 0;
    g = exp(-(-6:6) .^ 2 / 8); g = g / sum(g); Ds = conv2(g, g, Ds, 'same');
    thr = 0.5 * min(Ds(:));
    if thr > -0.05, return; end                                          % nothing clearly darker
    L = bwlabel(Ds < thr);
    if max(L(:)) == 0, return; end
    st = regionprops(L, 'Area', 'Centroid');
    [~, j] = max([st.Area]);
    obj = [st(j).Centroid, sqrt(st(j).Area / pi)];
end


function plotNovel(NO, X, Y, cx, cy, R, lab, un)
    f = figure('Color', 'w', 'Name', 'Novel object', 'Position', [100 60 1300 800]);
    ang = linspace(0, 2 * pi, 200); o = NO.object; nA = numel(lab);
    ax = subplot(2, 3, 1, 'Parent', f);
    if ~isempty(NO.diffImage)
        imagesc(ax, NO.diffImage); colormap(ax, gray); colorbar(ax); axis(ax, 'image'); hold(ax, 'on');
        title(ax, 'after - before (dark = new object)');
    else
        hold(ax, 'on'); set(ax, 'YDir', 'reverse'); axis(ax, 'image'); title(ax, 'object');
    end
    plot(ax, cx + R * cos(ang), cy + R * sin(ang), 'c-');
    plot(ax, o(1) + o(3) * cos(ang), o(2) + o(3) * sin(ang), 'r-', 'LineWidth', 1.5);
    plot(ax, o(1) + NO.zonePx * cos(ang), o(2) + NO.zonePx * sin(ang), 'r:', 'LineWidth', 1.2);
    set(ax, 'XTick', [], 'YTick', []);
    nm = {'before', 'after'}; mk = {NO.bef, NO.aft};
    for w = 1:2
        ax = subplot(2, 3, 1 + w, 'Parent', f); hold(ax, 'on');
        m = repmat(mk{w}, 1, nA) & isfinite(X);
        ed = linspace(-1.05 * R, 1.05 * R, 80);
        Hh = hist2_(X(m) - cx, Y(m) - cy, ed);
        imagesc(ax, ed + cx, ed + cy, log10(Hh' / max(sum(Hh(:)), 1) + 1e-6)); axis(ax, 'image');
        set(ax, 'YDir', 'reverse'); colormap(ax, hot);
        aa = NO.thObj + [-NO.halfW NO.halfW];
        for s2 = aa, plot(ax, cx + [0.8 1.05] * R * cos(s2), cy + [0.8 1.05] * R * sin(s2), 'c-', 'LineWidth', 1.2); end
        plot(ax, o(1) + o(3) * cos(ang), o(2) + o(3) * sin(ang), 'c-', 'LineWidth', 1.2);
        set(ax, 'XTick', [], 'YTick', []); title(ax, sprintf('%s: where the animals are (cyan = object, wall stretch)', nm{w}));
    end
    col = lines(nA);
    ax = subplot(2, 3, 4, 'Parent', f); hold(ax, 'on');
    for a = 1:nA, plot(ax, NO.tc, NO.TCr(:, a), '-', 'Color', col(a, :)); end
    plot(ax, NO.tc, meanNan(NO.TCr, 2), 'k-', 'LineWidth', 2);
    yl = [0 100]; plot(ax, [0 0], yl, 'r-'); plot(ax, NO.settle * [1 1], yl, 'r:'); ylim(ax, yl);
    xlabel(ax, 'min from the object going in (light phase)'); ylabel(ax, 'rest (% of time)'); title(ax, 'Rest around the object'); box(ax, 'on');
    ax = subplot(2, 3, 5, 'Parent', f); hold(ax, 'on');
    for a = 1:nA, plot(ax, NO.tc, NO.TCs(:, a), '-', 'Color', col(a, :)); end
    plot(ax, NO.tc, meanNan(NO.TCs, 2), 'k-', 'LineWidth', 2);
    yl = [0 max(3 * NO.secChance, max(NO.TCs(:)))]; plot(ax, [0 0], yl, 'r-'); plot(ax, NO.settle * [1 1], yl, 'r:');
    plot(ax, xlim(ax), NO.secChance * [1 1], 'k--'); ylim(ax, yl);
    xlabel(ax, 'min from the object going in'); ylabel(ax, '% of wall time next to the object');
    title(ax, 'Wall next to the object (dashed = chance)'); box(ax, 'on');
    ax = subplot(2, 3, 6, 'Parent', f); hold(ax, 'on');
    show = [1 4 7]; V = NO.values;
    for qq = 1:3
        q = show(qq);
        for a = 1:nA
            plot(ax, qq + [-0.15 0.15], [V(a, q, 1) V(a, q, 2)], '-o', 'Color', col(a, :), 'MarkerFaceColor', col(a, :), 'MarkerSize', 4);
        end
    end
    set(ax, 'XTick', 1:3, 'XTickLabel', NO.metrics(show)); xlim(ax, [0.5 3.5]); ylabel(ax, '% (crossings: per hour)');
    title(ax, 'before (left) vs after (right), per animal'); box(ax, 'on');
end


function T = mkT(rows, varargin)
% cell2table that also works for no rows
    if isempty(rows), T = table(); else, T = cell2table(rows, varargin{:}); end
end
