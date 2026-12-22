function W = wallShare(groups, varargin)
%WALLSHARE  Time near the container wall, without identities, for any group
%analysed with the tracking-free method (drift.mat of runSessions).
%
%   W = wallShare({'10-A', d102; '10-B', d105; '10-C', d104; '6-A', d61; ...
%                  '5-A', d51; '5-B', d52; '5-C', d54; '3-A', d3}, ...
%                 'Skip', {'3-A', '20190803_11-35', 'dark'; '3-A', '20190804_12-35', 'dark'})
%
%   groups: n x 2 cell {label, folder}; every drift.mat below the folder is
%   one session.
%   Per session the wall is fitted from the animals' own positions (outer
%   edge of their dense ring along the wall, as in sleapWall / speakerWall),
%   and the scale (px per mm, bottom plane) comes from sessionPxPerMm
%   (jar rim of that session), else 'PxPerMm'. Every followed animal in
%   every sample (every 30 s) counts once:
%     nearWallPct       share of animal positions within 'WallMm' of the wall
%     nearWallStillPct  the same for animals classed still / moving
%     medianWallDistMm  median distance from the wall
%     chancePct         expected share if positions were spread evenly over
%                       the area inside the wall: 1 - ((R - WallMm) / R)^2
%   Rows: group x session x phase (light / dark), at least 'MinHours'.
%   Summary: per group and phase, hours-weighted over sessions.
%   Positions are spot centres, not body centres, and include the few false
%   detections that remain after keeping the darkest N per frame; compare
%   with sleapWall where a group has SLEAP tracks (6-A, 10-C, 3-A).
%
%   Options
%     'WallMm'    near-wall band (default 5, as sleapWall)
%     'PxPerMm'   scale where sessionPxPerMm fails (default 4.97)
%     'RadiusMm'  wall radius instead of each session's fit, with the fitted
%                 centre: a number in mm (one radius for all), or 'group' (the
%                 median fitted radius of that group's sessions: the same jar,
%                 robust to a single failed fit); fittedRadiusMm is still listed
%     'MinHours'  shortest session x phase kept (default 0.5)
%     'Skip'      m x 3 cell {group, session, 'light'|'dark'} left out,
%                 e.g. phases below the 40% detection rule
%     'Exclude'   k x 2 cell of clock times {'2019-07-24 20:48', '2019-07-24 21:50'}
%     'Out'       xlsx (default wallShare.xlsx in the current folder)

    p = inputParser;
    p.addParameter('WallMm', 5);
    p.addParameter('PxPerMm', 4.97);
    p.addParameter('RadiusMm', []);
    p.addParameter('MinHours', 0.5);
    p.addParameter('Skip', cell(0, 3));
    p.addParameter('Exclude', cell(0, 2));
    p.addParameter('Out', fullfile(pwd, 'wallShare.xlsx'));
    p.parse(varargin{:}); opt = p.Results;
    exW = zeros(0, 2);
    E = opt.Exclude; if ~isempty(E) && size(E, 2) ~= 2, E = reshape(E, 2, [])'; end
    for k = 1:size(E, 1), exW(k, :) = [datenum(E{k, 1}), datenum(E{k, 2})]; end

    rows = {};
    for g = 1:size(groups, 1)
        F = dir(fullfile(groups{g, 2}, '**', 'drift.mat'));
        fprintf('\n== %s: %d session(s)\n', groups{g, 1}, numel(F));
        Rgroup = [];
        if ischar(opt.RadiusMm) && strcmpi(opt.RadiusMm, 'group')       % median fitted radius of the group's sessions
            rr = nan(1, numel(F));
            for f = 1:numel(F)
                Lq = load(fullfile(F(f).folder, 'drift.mat'));
                if ~isfield(Lq, 'D') || ~isfield(Lq.D, 'samples'), continue; end
                Pq = zeros(0, 2);
                for s = 1:numel(Lq.D.samples), v = Lq.D.samples(s).vectors; if ~isempty(v), Pq = [Pq; v(:, 1:2)]; end, end %#ok<AGROW>
                if size(Pq, 1) < 200, continue; end
                [~, ~, Rq] = fitWall(Pq(:, 1), Pq(:, 2));
                try, pq = sessionPxPerMm(F(f).folder); catch, pq = opt.PxPerMm; end
                rr(f) = Rq / pq;
            end
            Rgroup = median(rr, 'omitnan');
            fprintf('  group wall radius %.1f mm (median of %d sessions; range %.1f-%.1f)\n', Rgroup, sum(isfinite(rr)), min(rr), max(rr));
        end
        for f = 1:numel(F)
            folder = F(f).folder; [~, sess] = fileparts(folder);
            L = load(fullfile(folder, 'drift.mat'));
            if ~isfield(L, 'D') || ~isfield(L.D, 'samples'), continue; end
            S = L.D.samples;
            t0 = NaN;
            if isfield(L.D, 'options') && isfield(L.D.options, 'StartTime') && ~isempty(L.D.options.StartTime)
                t0 = L.D.options.StartTime; if ischar(t0) || isstring(t0), t0 = datenum(char(t0)); end
            end
            % positions: x, y, still, phase, sample index
            P = zeros(0, 5); keep = true(1, numel(S)); phs = nan(1, numel(S));
            for s = 1:numel(S), if ~isempty(S(s).phase), phs(s) = S(s).phase; end, end
            for s = 1:numel(S)
                if isnan(phs(s)), keep(s) = false; continue; end
                if ~isempty(exW) && isfinite(t0)
                    tc = t0 + S(s).t / 86400;
                    if any(tc >= exW(:, 1) & tc <= exW(:, 2)), keep(s) = false; continue; end
                end
                v = S(s).vectors;
                if isempty(v), continue; end
                P = [P; v(:, 1:2), v(:, 7) == 0, repmat(phs(s), size(v, 1), 1), repmat(s, size(v, 1), 1)]; %#ok<AGROW>
            end
            if size(P, 1) < 200, fprintf('  %s: too few positions, skipped\n', sess); continue; end
            [cx, cy, R] = fitWall(P(:, 1), P(:, 2));
            try
                pxmm = sessionPxPerMm(folder); src = 'rim';
            catch
                pxmm = opt.PxPerMm; src = 'default';
            end
            Rfit = R / pxmm;
            if ~isempty(Rgroup), R = Rgroup * pxmm;                    % group median radius, fitted centre
            elseif isnumeric(opt.RadiusMm) && ~isempty(opt.RadiusMm), R = opt.RadiusMm * pxmm; end   % given radius, fitted centre
            Rmm = R / pxmm;
            dW = (R - hypot(P(:, 1) - cx, P(:, 2) - cy)) / pxmm;       % mm inside the wall (negative = outside)
            near = dW <= opt.WallMm;
            chance = 100 * (1 - ((Rmm - opt.WallMm) / Rmm) ^ 2);
            fprintf('  %-26s wall radius %.1f mm (fitted %.1f; %.2f px/mm, %s)\n', sess, Rmm, Rfit, pxmm, src);
            for q = [1 0]
                ph = 'dark'; if q == 1, ph = 'light'; end
                if any(strcmp(opt.Skip(:, 1), groups{g, 1}) & strcmp(opt.Skip(:, 2), sess) & strcmp(opt.Skip(:, 3), ph))
                    fprintf('    %s skipped (''Skip'')\n', ph); continue
                end
                sm = find(keep & phs == q);
                hrs = numel(sm) * 0.5 / 60;
                m = P(:, 4) == q;
                if hrs < opt.MinHours || ~any(m), continue; end
                st = m & P(:, 3) == 1; mv = m & P(:, 3) == 0;
                rows(end + 1, :) = {groups{g, 1}, sess, ph, round(hrs, 2), round(sum(m) / numel(sm), 2), ...
                    round(pxmm, 3), round(Rfit, 1), round(100 * mean(near(m)), 1), round(100 * mean(near(st)), 1), ...
                    round(100 * mean(near(mv)), 1), round(median(dW(m)), 2), round(chance, 1)}; %#ok<AGROW>
            end
        end
    end
    vn = {'group', 'session', 'phase', 'hours', 'animalsPerSample', 'pxPerMm', 'fittedRadiusMm', ...
          'nearWallPct', 'nearWallStillPct', 'nearWallMovingPct', 'medianWallDistMm', 'chancePct'};
    W.rows = cell2table(rows, 'VariableNames', vn);

    % ---- summary per group and phase (hours-weighted) -------------------------
    T = W.rows; sm = {};
    for g = 1:size(groups, 1)
        for ph = {'light', 'dark'}
            m = strcmp(T.group, groups{g, 1}) & strcmp(T.phase, ph{1});
            if ~any(m), continue; end
            w = T.hours(m); wm = @(x) sum(w .* x, 'omitnan') / sum(w(isfinite(x)));
            sm(end + 1, :) = {groups{g, 1}, ph{1}, sum(m), round(sum(w), 1), round(wm(T.nearWallPct(m)), 1), ...
                round(min(T.nearWallPct(m)), 1), round(max(T.nearWallPct(m)), 1), round(wm(T.nearWallStillPct(m)), 1), ...
                round(wm(T.nearWallMovingPct(m)), 1), round(wm(T.chancePct(m)), 1)}; %#ok<AGROW>
        end
    end
    W.summary = cell2table(sm, 'VariableNames', {'group', 'phase', 'sessions', 'hours', 'nearWallPct', ...
        'minSessionPct', 'maxSessionPct', 'stillNearWallPct', 'movingNearWallPct', 'chancePct'});
    fprintf('\nNear the wall (within %g mm), hours-weighted over sessions:\n', opt.WallMm);
    disp(W.summary)
    if exist(opt.Out, 'file'), delete(opt.Out); end
    writetable(W.rows, opt.Out, 'Sheet', 'sessions');
    writetable(W.summary, opt.Out, 'Sheet', 'summary');
    fprintf('Saved %s\n', opt.Out);
end


function [cx, cy, R] = fitWall(x, y)
% outer edge of the dense ring of positions (as in sleapWall / speakerWall)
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
