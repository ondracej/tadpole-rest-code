function R = finalChecks(G, varargin)
%FINALCHECKS  Final checks of the tadpole rest paper on the existing SLEAP data:
%   1. robustness of identity-free rest to detection (frames with >= k animals found)
%   2. timing of the drop and recovery of rest across the night
%   3. close passes through the night: do they follow rest?
%   4. rest place vs. infrared light along the wall, combined over groups
%
%   G: struct array, one element per group-night, with fields
%      name   e.g. '6-animal, night 1'
%      A      cell of sleapIndividuals structs that make up the night (pooled by clock hour)
%      I      groupInteractionsFree result that contains this night's passes (needs the
%             'clock' column of events, groupInteractionsFree from Dec 2026), or []
%      nAnimals  animals in the group
%      K      detection thresholds to test, e.g. [4 5 6] (default: nAnimals-3 : nAnimals)
%      W      cell of sleapWall results (current sleapWall, with W.light.tests) for test 4, or {}
%      group  group name for test 4 (nights of one group count once; default: name)
%
%   R = finalChecks(G, 'OutFile', 'G:\Tadpoles\final_checks.xlsx')
%
%   Options: 'LightsOff' 20+38/60, 'LightsOn' 8+31/60 (clock hours), 'OutFile' ''
%   (Excel workbook with one sheet per test), 'MinSamples' 600 (animal-samples per hour).
%
%   Identity-free rest as in sleapIndividuals: a detected animal rests at t when some
%   detection lies within the rest speed x 1 s of it 1 s before and 1 s after.

    p = inputParser;
    p.addParameter('LightsOff', 20 + 38/60);
    p.addParameter('LightsOn', 8 + 31/60);
    p.addParameter('OutFile', '');
    p.addParameter('MinSamples', 600);
    p.parse(varargin{:}); opt = p.Results;

    T1 = {}; T2 = {}; T3 = {}; T3h = {}; T4 = {};
    for g = 1:numel(G)
        Gg = G(g); nm = Gg.name;
        dur = mod(opt.LightsOn - opt.LightsOff, 24);           % hours of darkness
        if ~isfield(Gg, 'K') || isempty(Gg.K), Gg.K = max(1, Gg.nAnimals - 3):Gg.nAnimals; end
        S = samples(Gg.A);                                     % pooled samples of the night
        hr = floor(S.clock * 24);                              % absolute hour index
        dark = isDark(mod(S.clock * 24, 24), opt);

        % ---- 1. detection robustness ------------------------------------------------
        fprintf('\n=== %s ===\n1. Identity-free rest by detection (frames with >= k animals found)\n', nm);
        fprintf('   %8s %9s %9s %9s %12s\n', 'k', 'light %', 'dark %', 'dark-light', 'frames kept');
        if any(isfinite(S.vph))
            vL = 100 * sum(S.nr(S.vph == 1)) / max(1, sum(S.nd(S.vph == 1)));
            vD = 100 * sum(S.nr(S.vph == 0)) / max(1, sum(S.nd(S.vph == 0)));
            gr = cellfun(@(a) sprintf('%.0f/%.0f', a.groupRest(1), a.groupRest(2)), Gg.A(cellfun(@(a) isfield(a, 'groupRest'), Gg.A)), 'UniformOutput', false);
            fprintf(['   phases from the clock (%s-%s): light %.1f%%, dark %.1f%% | phases from video brightness: light %.1f%%, dark %.1f%%', ...
                     ' | sleapIndividuals (dark/light per part): %s\n'], hhmm(opt.LightsOff), hhmm(opt.LightsOn), ...
                    100 * sum(S.nr(~dark)) / max(1, sum(S.nd(~dark))), 100 * sum(S.nr(dark)) / max(1, sum(S.nd(dark))), vL, vD, strjoin(gr, ', '));
            mis = mean(xor(S.vph == 0, dark) & isfinite(S.vph));
            fprintf('   samples whose phase differs between clock and video: %.1f%%\n', 100 * mis);
        end
        ks = [0, Gg.K];
        for k = ks
            m = S.nd >= max(k, 1);
            L = 100 * sum(S.nr(m & ~dark)) / max(1, sum(S.nd(m & ~dark)));
            D = 100 * sum(S.nr(m & dark)) / max(1, sum(S.nd(m & dark)));
            kl = 100 * mean(m(~dark)); kd = 100 * mean(m(dark));
            lab = ternary(k == 0, 'all', sprintf('>= %d', k));
            fprintf('   %8s %9.1f %9.1f %+9.1f   light %3.0f%% dark %3.0f%%\n', lab, L, D, D - L, kl, kd);
            [hx, hy] = hourly(S, m, hr, opt);
            rc = recovery(hx, hy, dur);
            T1(end + 1, :) = {nm, lab, L, D, D - L, kl, kd, rc.minHour, rc.minRest, rc.halfHour}; %#ok<AGROW>
        end

        % ---- 2. timing of drop and recovery ----------------------------------------
        [hx, hy, hn] = hourly(S, true(size(S.nd)), hr, opt);
        rc = recovery(hx, hy, dur);
        fprintf('2. Across the night (whole clock hours that are fully light or fully dark): light baseline %.0f%%, lowest %.0f%% in the hour centred %.1f h after lights-off, ', rc.base, rc.minRest, rc.minHour);
        fprintf('half-way back in the hour centred %s, last fully dark hour %.0f%% (%.0f%% of the drop recovered)\n', ...
                ternary(isfinite(rc.halfHour), sprintf('%.1f h', rc.halfHour), 'not within the dark'), rc.lastDark, rc.fracRecovered);
        T2(end + 1, :) = {nm, rc.base, rc.minRest, rc.minHour, rc.halfHour, rc.lastDark, rc.fracRecovered}; %#ok<AGROW>

        % ---- 3. passes through the night -------------------------------------------
        if isfield(Gg, 'I') && ~isempty(Gg.I) && ismember('clock', Gg.I.events.Properties.VariableNames)
            E = Gg.I.events; eh = floor(E.clock * 24);
            dt = median(diff(S.t(:)), 'omitnan');
            uh = unique(hr);
            rows = nan(numel(uh), 6);
            for i = 1:numel(uh)
                w = hr == uh(i); ne = sum(eh == uh(i));
                restAnimalH = sum(S.nr(w)) * dt / 3600;              % resting animal-hours in that hour
                detAnimalH = sum(S.nd(w)) * dt / 3600;
                xc = sinceOff(uh(i) + 0.5, opt);
                rows(i, :) = [xc, 100 * sum(S.nr(w)) / max(1, sum(S.nd(w))), ne, ...
                              ne / max(detAnimalH, eps), ne / max(restAnimalH, eps), double(xc >= 0.5 && xc <= dur - 0.5)];
                if sum(S.nd(w)) < opt.MinSamples, rows(i, 2:5) = NaN; end
            end
            for i = 1:numel(uh)
                T3h(end + 1, :) = [{nm}, num2cell(rows(i, :))]; %#ok<AGROW>
            end
            dk = rows(:, 6) == 1 & all(isfinite(rows(:, 2:5)), 2);
            [r1, p1] = spearman(rows(dk, 2), rows(dk, 4));   % rest vs passes per detected animal-hour
            [r2, p2] = spearman(rows(dk, 2), rows(dk, 5));   % rest vs passes per resting animal-hour
            fprintf('3. Fully dark hours (n = %d): rest vs passes per animal-hour rho = %+.2f (p = %.3g); ', nnz(dk), r1, p1);
            fprintf('rest vs passes per resting animal-hour rho = %+.2f (p = %.3g)\n', r2, p2);
            T3(end + 1, :) = {nm, nnz(dk), r1, p1, r2, p2}; %#ok<AGROW>
        else
            fprintf('3. no passes with clock times (rerun groupInteractionsFree from Dec 2026)\n');
        end

        % ---- 4. rest place vs infrared ---------------------------------------------
        if isfield(Gg, 'W') && ~isempty(Gg.W)
            for w = 1:numel(Gg.W)
                Wk = Gg.W{w};
                if ~isfield(Wk, 'light') || ~isfield(Wk.light, 'tests'), continue; end
                Tt = Wk.light.tests; c = strtrim(cellstr(string(Tt.comparison)));
                j = find(startsWith(c, 'rest dark'), 1);
                if isempty(j), continue; end
                gp = nm; if isfield(Gg, 'group') && ~isempty(Gg.group), gp = Gg.group; end
                T4(end + 1, :) = {gp, nm, w, Tt.r(j), Tt.p(j)}; %#ok<AGROW>
            end
        end
    end

    % combined test 4: one value per group (its first session), so that the groups are independent.
    % Stouffer with signs (same direction in every group strengthens the result; opposite ones cancel),
    % and Fisher (direction ignored) for comparison.
    if ~isempty(T4)
        [~, first] = unique(T4(:, 1), 'stable');
        rv = cell2mat(T4(first, 4)); pv = min(max(cell2mat(T4(first, 5)), 1e-12), 1);
        z = sign(rv) .* sqrt(2) .* erfcinv(pv);                 % two-sided p -> signed z
        Z = sum(z) / sqrt(numel(z)); pS = erfc(abs(Z) / sqrt(2));
        X2 = -2 * sum(log(pv)); df = 2 * numel(pv); pF = 1 - gammainc(X2 / 2, df / 2);
        fprintf('\n4. Rest in the dark vs infrared along the wall (rotation tests):\n');
        for i = 1:size(T4, 1), fprintf('   %-28s %-28s r = %+.2f (p = %.3f)\n', T4{i, 1}, T4{i, 2}, T4{i, 4}, T4{i, 5}); end
        fprintf('   combined over %d groups (first session each): Stouffer Z = %.2f, p = %.3g; Fisher chi2(%d) = %.1f, p = %.3g\n', ...
                numel(first), Z, pS, df, X2, pF);
        R.irCombined = struct('groups', {T4(first, 1)}, 'Z', Z, 'pStouffer', pS, 'chi2', X2, 'df', df, 'pFisher', pF);
    end

    R.detection = cell2table(T1, 'VariableNames', {'night', 'minDetected', 'lightPct', 'darkPct', 'darkMinusLight', ...
                                                  'framesKeptLightPct', 'framesKeptDarkPct', 'lowestAtH', 'lowestPct', 'halfRecoveryH'});
    R.recovery = cell2table(T2, 'VariableNames', {'night', 'lightBaselinePct', 'lowestPct', 'lowestAtH', ...
                                                 'halfRecoveryH', 'lastDarkHourPct', 'dropRecoveredPct'});
    if ~isempty(T3)
        R.passes = cell2table(T3, 'VariableNames', {'night', 'darkHours', 'rhoRestVsPassesPerAnimalH', 'p1', ...
                                                   'rhoRestVsPassesPerRestingAnimalH', 'p2'});
        R.passesHourly = cell2table(T3h, 'VariableNames', {'night', 'hSinceLightsOff', 'restPct', 'passes', ...
                                                          'passesPerAnimalH', 'passesPerRestingAnimalH', 'dark'});
    end
    if ~isempty(T4), R.infrared = cell2table(T4, 'VariableNames', {'group', 'night', 'session', 'rRestDarkVsInfrared', 'p'}); end

    if ~isempty(opt.OutFile)
        fn = fieldnames(R);
        for i = 1:numel(fn)
            if istable(R.(fn{i})), writetable(R.(fn{i}), opt.OutFile, 'Sheet', fn{i}); end
        end
        fprintf('Saved %s\n', opt.OutFile);
    end
end


function S = samples(As)
% identity-free rest per sample, pooled over the parts of one night
    S.t = []; S.clock = []; S.nd = []; S.nr = []; S.vph = [];
    for k = 1:numel(As)
        A = As{k}; b = A.blocks(1);
        [nd, nr, tt] = freeRestCount(b.t, b.X, b.Y, 1, A.restSpeedPx);
        S.t = [S.t; tt(:)]; S.clock = [S.clock; startNum(A) + tt(:) / 86400];
        S.nd = [S.nd; nd(:)]; S.nr = [S.nr; nr(:)];
        if isfield(A, 'phaseT') && ~isempty(A.phaseT)            % light/dark as sleapIndividuals sees it (video brightness)
            v = interp1(A.phaseT(:), double(A.phaseV(:)), tt(:), 'nearest', 'extrap');
        else
            v = nan(numel(tt), 1);
        end
        S.vph = [S.vph; v];
    end
    [S.clock, o] = sort(S.clock); S.t = S.t(o); S.nd = S.nd(o); S.nr = S.nr(o); S.vph = S.vph(o);
end

function [x, y, n] = hourly(S, m, hr, opt)
% rest per clock hour from the samples in m; x = hours since lights-off (bin centres)
    uh = unique(hr); y = nan(numel(uh), 1); n = zeros(numel(uh), 1);
    for i = 1:numel(uh)
        w = m & hr == uh(i); n(i) = sum(S.nd(w));
        if n(i) > opt.MinSamples, y(i) = 100 * sum(S.nr(w)) / n(i); end
    end
    x = arrayfun(@(h) sinceOff(h + 0.5, opt), uh);
    x = x(1) + (uh - uh(1));                                   % keep time order across midnight
end

function rc = recovery(x, y, dur)
% x = centre of each clock hour in hours since lights-off. Only whole hours are used: hours that
% contain a switch (lights-off at 20:38 falls inside 20-21 h, lights-on inside 08-09 h) are left out.
% light baseline = mean of the (up to 4) fully light hours before lights-off; lowest = minimum in the
% first 4 fully dark hours; half-recovery = first later fully dark hour with rest >= lowest + half the drop
    base = mean(y(x <= -0.5 & x >= -4.5), 'omitnan');
    e = find(x >= 0.5 & x < 4.5 & isfinite(y));
    rc = struct('base', base, 'minRest', NaN, 'minHour', NaN, 'halfHour', NaN, 'lastDark', NaN, 'fracRecovered', NaN);
    if isempty(e), return; end
    [mn, j] = min(y(e)); j = e(j);
    rc.minRest = mn; rc.minHour = x(j);
    later = find(x > x(j) & x <= dur - 0.5 & isfinite(y));
    hit = later(y(later) >= mn + 0.5 * (base - mn));
    if ~isempty(hit), rc.halfHour = x(hit(1)); end
    ld = find(x <= dur - 0.5 & x >= 0.5 & isfinite(y), 1, 'last');
    if ~isempty(ld)
        rc.lastDark = y(ld); rc.fracRecovered = 100 * (y(ld) - mn) / max(base - mn, eps);
    end
end

function d = isDark(hod, opt)
    if opt.LightsOff > opt.LightsOn, d = hod >= opt.LightsOff | hod < opt.LightsOn;
    else, d = hod >= opt.LightsOff & hod < opt.LightsOn; end
end

function x = sinceOff(hAbs, opt)
% absolute hour index (hours since day 0) -> hours since the preceding lights-off
    hod = mod(hAbs, 24);
    x = mod(hod - opt.LightsOff, 24);
    if x > 15.5, x = x - 24; end
end

function [r, p] = spearman(a, b)
    a = a(:); b = b(:); ok = isfinite(a) & isfinite(b); a = a(ok); b = b(ok); n = numel(a);
    if n < 4, r = NaN; p = NaN; return; end
    ra = tiedrank(a); rb = tiedrank(b);
    ra = ra - mean(ra); rb = rb - mean(rb);
    r = sum(ra .* rb) / sqrt(sum(ra .^ 2) * sum(rb .^ 2));       % Pearson on ranks = Spearman
    t = r * sqrt((n - 2) / max(1 - r ^ 2, eps)); v = n - 2;
    p = betainc(v / (v + t ^ 2), v / 2, 0.5);                    % two-sided t test, no toolbox needed
end

function r = tiedrank(v)
    [~, o] = sort(v); r = zeros(size(v)); r(o) = 1:numel(v);
    [u, ~, j] = unique(v);
    for k = 1:numel(u)
        w = j == k; if nnz(w) > 1, r(w) = mean(r(w)); end
    end
end

function t0 = startNum(A)
    v = A.options.StartTime;
    if isnumeric(v), t0 = v; elseif isa(v, 'datetime'), t0 = datenum(v);
    else, try, t0 = datenum(char(v), 'yyyy-mm-dd HH:MM:SS'); catch, t0 = datenum(char(v)); end
    end
end

function s = hhmm(h)
    s = sprintf('%02d:%02d', floor(h), round(60 * (h - floor(h))));
end

function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end

function [nd, nr, tt] = freeRestCount(t, X, Y, lag, speed)
% copy of sleapIndividuals' groupRestCount: an animal rests at t if some
% detection lies within speed*lag of it at t-lag and at t+lag; labels unused
    maxD = speed * lag; nF = numel(t);
    nd = zeros(nF, 1); nr = zeros(nF, 1); okF = false(nF, 1);
    tol = 0.3 * lag; t = t(:);
    I1 = interp1(t, (1:nF)', t - lag, 'nearest'); I2 = interp1(t, (1:nF)', t + lag, 'nearest');
    for f = 1:nF
        i1 = I1(f); i2 = I2(f);
        if isnan(i1) || isnan(i2) || abs(t(i1) - (t(f) - lag)) > tol || abs(t(i2) - (t(f) + lag)) > tol, continue; end
        a = isfinite(X(f, :)); b = isfinite(X(i1, :)); c = isfinite(X(i2, :));
        if ~any(a) || sum(b) < sum(a) || sum(c) < sum(a), continue; end
        x = X(f, a)'; y = Y(f, a)';
        db = min(hypot(x - X(i1, b), y - Y(i1, b)), [], 2);
        dc = min(hypot(x - X(i2, c), y - Y(i2, c)), [], 2);
        nd(f) = numel(x); nr(f) = sum(db <= maxD & dc <= maxD); okF(f) = true;
    end
    nd = nd(okF); nr = nr(okF); tt = t(okF);
end
