function L = sleapLeaders(As, varargin)
%SLEAPLEADERS  Coupling of activity between identity-tracked animals and
%who starts group activity (output of sleapIndividuals).
%
%   L = sleapLeaders({A1, A2x}, 'Names', {'11-09', '19-17'}, ...
%                    'OutFile', [d61 'sleap_leaders.xlsx'])
%
%   1. STATE COUPLING. For every ordered pair (focal i, other j) and phase:
%      P(j moving | i moving), P(j moving | i quiet) and P(j moving), each
%      against the same with j's timeline shifted by 5-30 min (keeps slow
%      shared trends, breaks moment-to-moment coupling). Also split by the
%      distance between the two (< 'NearMm' vs > 'FarMm').
%   2. HOW MANY MOVE AT ONCE. Distribution of the number of animals moving
%      (samples with all animals tracked) against independently shifted
%      timelines: more "all quiet" and "many moving" than the null = the
%      group switches together.
%   3. WHO LEADS (lagged). C_ij(lag) = P(j moving at t+lag | i moving at t)
%      - P(j moving at t+lag | i quiet at t), lags 1..'MaxLagS' s.
%      Lead index i->j = mean C_ij - mean C_ji: > 0 = j's activity follows
%      i's more than the reverse. Per animal: mean over partners; p from
%      shifted timelines.
%   4. INITIATORS. Group quiet = every animal tracked and resting for at
%      least 'QuietS' s. The animal(s) whose movement ends it is the
%      initiator (ties share the credit); the start is "followed" if at
%      least one other animal moves within 'FollowS' s. Per animal: share
%      of initiations and of followed initiations, against the same
%      analysis on independently shifted timelines (expected share given
%      how often each animal moves at all).
%   Rest/moving = sleapIndividuals' rest threshold (A.restSpeedPx).
%   Options: 'NearMm' 10, 'FarMm' 30, 'MaxLagS' 10, 'QuietS' 10,
%   'FollowS' 5, 'NShuffle' 200, 'Names', 'OutFile', 'Plot' true.
    p = inputParser;
    p.addParameter('Names', {});
    p.addParameter('NearMm', 10);
    p.addParameter('FarMm', 30);
    p.addParameter('MaxLagS', 10);
    p.addParameter('QuietS', 10);
    p.addParameter('FollowS', 5);
    p.addParameter('NShuffle', 200);
    p.addParameter('ShiftMinS', 300);
    p.addParameter('ShiftMaxS', 1800);
    p.addParameter('OutFile', '');
    p.addParameter('Plot', true);
    p.parse(varargin{:}); opt = p.Results;
    if ~iscell(As), As = {As}; end
    names = opt.Names;
    if isempty(names), names = arrayfun(@(k) sprintf('S%d', k), 1:numel(As), 'UniformOutput', false); end
    phN = {'dark', 'light'};
    rng(1);
    % accumulators keyed by label
    allLab = {};
    for s = 1:numel(As), allLab = union(allLab, As{s}.blocks(1).labels, 'stable'); end
    nL = numel(allLab);
    lagS = 1:opt.MaxLagS;
    % per phase: counts for coupling [i, j]: n(i moving), n(j moving & i moving), n(i quiet), n(j mov & i quiet), n, n(j mov)
    Cobs = zeros(nL, nL, 6, 2); Cnul = zeros(nL, nL, 6, 2);
    CnearObs = zeros(2, 2, 2); CnearNul = zeros(2, 2, 2);   % [near/far, (j mov & i mov count, i mov count)], phase
    CfarObs = CnearObs; CfarNul = CnearNul;
    % lagged: sums for C_ij(lag): [n(i mov), n(i mov & j mov later), n(i quiet), n(i quiet & j mov later)]
    Lobs = zeros(nL, nL, numel(lagS), 4);
    LnulSh = cell(1, opt.NShuffle); for q = 1:opt.NShuffle, LnulSh{q} = zeros(nL, nL, numel(lagS), 4); end
    % group counts: histogram of number moving, per phase
    Kobs = zeros(nL + 1, 2); Knul = zeros(nL + 1, 2);
    % initiations
    Iobs = zeros(nL, 2, 2);                                  % [animal, (initiations, followed), phase]
    InulSh = zeros(nL, 2, 2, opt.NShuffle);
    for s = 1:numel(As)
        A = As{s};
        pxmm = A.pxPerMm; thr = A.restSpeedPx;
        for b = 1:numel(A.blocks)
            t = A.blocks(b).t(:); X = A.blocks(b).X; Y = A.blocks(b).Y;
            if numel(t) < 1000, continue; end
            [~, loc] = ismember(A.blocks(b).labels, allLab);
            dtm = median(diff(t)); n = numel(t); nA = size(X, 2);
            ph = interp1(A.phaseT, double(A.phaseV), t, 'nearest', 'extrap');
            spd = speed2s(t, X, Y);
            valid = isfinite(spd);
            mov = spd >= thr & valid;                         % moving; quiet = valid & ~mov
            gapAt = [false; diff(t) > 3 * dtm]; cg = cumsum(gapAt);
            minSh = round(opt.ShiftMinS / dtm); maxSh = round(opt.ShiftMaxS / dtm);
            if n <= 2 * maxSh + 10, continue; end
            lagN = max(1, round(lagS / dtm));
            nearPx = opt.NearMm * pxmm; farPx = opt.FarMm * pxmm;
            % ---- 1 + 3: pairs -------------------------------------------------------
            for i = 1:nA
                for j = 1:nA
                    if i == j, continue; end
                    D = hypot(X(:, i) - X(:, j), Y(:, i) - Y(:, j));
                    for q = 0:opt.NShuffle
                        if q == 0, mj = mov(:, j); vj = valid(:, j);
                        else
                            sh = randShift(minSh, maxSh);
                            mj = circshift(mov(:, j), sh); vj = circshift(valid(:, j), sh);
                        end
                        for phs = 0:1
                            m = valid(:, i) & vj & ph == phs;
                            c = [sum(m & mov(:, i)), sum(m & mov(:, i) & mj), sum(m & ~mov(:, i)), ...
                                 sum(m & ~mov(:, i) & mj), sum(m), sum(m & mj)];
                            if q == 0
                                Cobs(loc(i), loc(j), :, phs + 1) = squeeze(Cobs(loc(i), loc(j), :, phs + 1)) + c(:);
                                for z = 1:2
                                    if z == 1, mz = m & D < nearPx; else, mz = m & D > farPx; end
                                    if z == 1
                                        CnearObs(:, 1, phs + 1) = CnearObs(:, 1, phs + 1) + [sum(mz & mov(:, i) & mj); sum(mz & mov(:, i))];
                                    else
                                        CfarObs(:, 1, phs + 1) = CfarObs(:, 1, phs + 1) + [sum(mz & mov(:, i) & mj); sum(mz & mov(:, i))];
                                    end
                                end
                            else
                                Cnul(loc(i), loc(j), :, phs + 1) = squeeze(Cnul(loc(i), loc(j), :, phs + 1)) + c(:) / opt.NShuffle;
                                Dq = D;                        % distance is not shifted: same pairs of places
                                for z = 1:2
                                    if z == 1, mz = m & Dq < nearPx; else, mz = m & Dq > farPx; end
                                    v = [sum(mz & mov(:, i) & mj); sum(mz & mov(:, i))] / opt.NShuffle;
                                    if z == 1, CnearNul(:, 1, phs + 1) = CnearNul(:, 1, phs + 1) + v;
                                    else, CfarNul(:, 1, phs + 1) = CfarNul(:, 1, phs + 1) + v; end
                                end
                            end
                        end
                        % lagged (both phases pooled)
                        for g = 1:numel(lagN)
                            k1 = 1:n - lagN(g); k2 = k1 + lagN(g);
                            okg = valid(k1, i) & vj(k2) & ~(cg(k2) - cg(k1) > 0);
                            mi = mov(k1, i); mjl = mj(k2);
                            c = [sum(okg & mi), sum(okg & mi & mjl), sum(okg & ~mi), sum(okg & ~mi & mjl)];
                            if q == 0, Lobs(loc(i), loc(j), g, :) = squeeze(Lobs(loc(i), loc(j), g, :)) + c(:);
                            else, LnulSh{q}(loc(i), loc(j), g, :) = squeeze(LnulSh{q}(loc(i), loc(j), g, :)) + c(:); end
                        end
                    end
                end
            end
            % ---- 2 + 4: group ----------------------------------------------------------
            nQ = max(1, round(opt.QuietS / dtm)); nF = max(1, round(opt.FollowS / dtm));
            for q = 0:opt.NShuffle
                if q == 0, M = mov; V = valid;
                else
                    M = mov; V = valid;
                    for a = 2:nA                                % animal 1 fixed, others shifted
                        sh = randShift(minSh, maxSh); M(:, a) = circshift(mov(:, a), sh); V(:, a) = circshift(valid(:, a), sh);
                    end
                end
                allV = all(V, 2);
                k = sum(M, 2);
                for phs = 0:1
                    h = histc_(k(allV & ph == phs), 0:nA);
                    if q == 0, Kobs(1:nA + 1, phs + 1) = Kobs(1:nA + 1, phs + 1) + h(:);
                    else, Knul(1:nA + 1, phs + 1) = Knul(1:nA + 1, phs + 1) + h(:) / opt.NShuffle; end
                end
                quiet = allV & k == 0;
                run = zeros(n, 1);
                for r = 2:n
                    if quiet(r) && ~gapAt(r), run(r) = run(r - 1) + 1; elseif quiet(r), run(r) = 1; end
                end
                ends = find(run(1:end - 1) >= nQ & ~quiet(2:end) & allV(2:end) & ~gapAt(2:end));
                ends = ends(ends + 1 + nF <= n);
                for e = ends(:)'
                    who = find(M(e + 1, :)); if isempty(who), continue; end
                    others = setdiff(1:nA, who);
                    fol = any(any(M(e + 2:e + 1 + nF, others)));
                    phs = ph(e + 1) + 1;
                    for w = who
                        if q == 0
                            Iobs(loc(w), :, phs) = Iobs(loc(w), :, phs) + [1, fol] / numel(who);
                        else
                            InulSh(loc(w), :, phs, q) = InulSh(loc(w), :, phs, q) + [1, fol] / numel(who);
                        end
                    end
                end
            end
        end
    end
    Inul = mean(InulSh, 4);
    % ---- tables -------------------------------------------------------------------------
    sz = labelSizes(As, allLab);
    rows = {};
    for phs = 1:2
        o = squeeze(sum(sum(Cobs(:, :, :, phs), 1), 2)); u = squeeze(sum(sum(Cnul(:, :, :, phs), 1), 2));
        if o(5) == 0, continue; end
        rows(end + 1, :) = {phN{phs}, o(6) / o(5), o(2) / o(1), u(2) / u(1), o(4) / o(3), u(4) / u(3), ...
                            (o(2) / o(1)) / (o(4) / o(3)), (u(2) / u(1)) / (u(4) / u(3)), ...
                            CnearObs(1, 1, phs) / CnearObs(2, 1, phs), CnearNul(1, 1, phs) / CnearNul(2, 1, phs), ...
                            CfarObs(1, 1, phs) / CfarObs(2, 1, phs), CfarNul(1, 1, phs) / CfarNul(2, 1, phs)}; %#ok<AGROW>
    end
    TC = cell2table(rows, 'VariableNames', {'phase', 'pOtherMoving', 'pOtherMoving_focalMoving', 'null_focalMoving', ...
                    'pOtherMoving_focalQuiet', 'null_focalQuiet', 'ratioMovingVsQuiet', 'nullRatio', ...
                    'pOtherMoving_focalMoving_near', 'null_near', 'pOtherMoving_focalMoving_far', 'null_far'});
    % group counts
    rowsK = {};
    for phs = 1:2
        if sum(Kobs(:, phs)) == 0, continue; end
        for c = 0:nL
            rowsK(end + 1, :) = {phN{phs}, c, Kobs(c + 1, phs) / sum(Kobs(:, phs)), Knul(c + 1, phs) / sum(Knul(:, phs))}; %#ok<AGROW>
        end
    end
    TK = cell2table(rowsK, 'VariableNames', {'phase', 'nMoving', 'fractionObserved', 'fractionShifted'});
    % lead index
    Cij = cfun(Lobs);                                          % nL x nL x lags
    CijN = cellfun(@cfun, LnulSh, 'UniformOutput', false);
    LI = nmean3(Cij) - nmean3(Cij)';
    LIn = cellfun(@(c) nmean3(c) - nmean3(c)', CijN, 'UniformOutput', false);
    rowsL = {};
    for i = 1:nL
        for j = 1:nL
            if i == j || ~isfinite(LI(i, j)), continue; end
            nv = cellfun(@(x) x(i, j), LIn);
            rowsL(end + 1, :) = {allLab{i}, allLab{j}, sz(i) / sz(j), LI(i, j), mean(abs(nv) >= abs(LI(i, j)))}; %#ok<AGROW>
        end
    end
    TL = cell2table(rowsL, 'VariableNames', {'leader', 'follower', 'sizeRatio', 'leadIndex', 'pShifted'});
    % per animal
    rowsA = {};
    for i = 1:nL
        li = nmeanv(LI(i, setdiff(1:nL, i)));
        nv = cellfun(@(x) nmeanv(x(i, setdiff(1:nL, i))), LIn);
        for phs = 1:2
            tot = sum(Iobs(:, 1, phs)); totN = sum(Inul(:, 1, phs));
            if tot == 0, continue; end
            shN = squeeze(InulSh(i, 1, phs, :)) ./ max(eps, squeeze(sum(InulSh(:, 1, phs, :), 1)));
            rowsA(end + 1, :) = {allLab{i}, sz(i), phN{phs}, Iobs(i, 1, phs), Iobs(i, 1, phs) / tot, Inul(i, 1, phs) / totN, ...
                                 mean(shN >= Iobs(i, 1, phs) / tot), Iobs(i, 2, phs) / max(eps, Iobs(i, 1, phs)), ...
                                 Inul(i, 2, phs) / max(eps, Inul(i, 1, phs)), li, mean(abs(nv) >= abs(li))}; %#ok<AGROW>
        end
    end
    TA = cell2table(rowsA, 'VariableNames', {'animal', 'sizeMm', 'phase', 'initiations', 'shareOfInitiations', ...
                    'shareExpected', 'pShareHigher', 'pFollowed', 'pFollowedExpected', 'leadIndex', 'pLeadShifted'});
    % ---- print ----------------------------------------------------------------------------
    fprintf('\n=== 1. STATE COUPLING (moving = speed >= rest threshold; null = other animal shifted 5-30 min) ===\n');
    disp(TC)
    fprintf(['  e.g. ratioMovingVsQuiet = P(other moving | focal moving) / P(other moving | focal quiet); ', ...
             'nullRatio = the same for shifted timelines\n']);
    fprintf('\n=== 2. NUMBER OF ANIMALS MOVING AT ONCE (all animals tracked) ===\n');
    for phs = 1:2
        m = strcmp(TK.phase, phN{phs}); if ~any(m), continue; end
        fprintf('  %-5s', phN{phs}); fprintf('  %d: %4.1f%% (%4.1f%%)', [TK.nMoving(m)'; 100 * TK.fractionObserved(m)'; 100 * TK.fractionShifted(m)']);
        fprintf('\n');
    end
    fprintf('  (observed (shifted timelines))\n');
    fprintf('\n=== 3 + 4. LEADERS AND INITIATORS (group quiet >= %g s; followed = another moves within %g s) ===\n', ...
            opt.QuietS, opt.FollowS);
    disp(TA)
    fprintf('  leadIndex > 0: the others'' activity follows this animal''s more than the reverse (lags 1-%g s).\n', opt.MaxLagS);
    if nL >= 4
        ui = unique(TA.animal, 'stable'); li = zeros(numel(ui), 1); si = li;
        for k = 1:numel(ui), r = find(strcmp(TA.animal, ui{k}), 1); li(k) = TA.leadIndex(r); si(k) = TA.sizeMm(r); end
        fprintf('  Size vs lead index across animals: Spearman rho = %.2f\n', spearman_(si, li));
    end
    L.coupling = TC; L.countMoving = TK; L.leadPairs = TL; L.perAnimal = TA; L.lagC = Cij; L.lagS = lagS; L.labels = allLab;
    if ~isempty(opt.OutFile)
        try
            writetable(TC, opt.OutFile, 'Sheet', 'coupling');
            writetable(TK, opt.OutFile, 'Sheet', 'n moving');
            writetable(TA, opt.OutFile, 'Sheet', 'per animal');
            writetable(TL, opt.OutFile, 'Sheet', 'lead pairs');
            fprintf('Saved %s\n', opt.OutFile);
        catch err, fprintf('Could not save: %s\n', err.message);
        end
    end
    if opt.Plot, plotL(L, phN); end
end


% =========================================================================
function sh = randShift(minSh, maxSh)
    sh = (2 * (rand < 0.5) - 1) * (minSh + randi(max(1, maxSh - minSh)));
end

function C = cfun(Lc)
% C_ij(lag) = P(j mov later | i mov) - P(j mov later | i quiet)
    C = Lc(:, :, :, 2) ./ Lc(:, :, :, 1) - Lc(:, :, :, 4) ./ Lc(:, :, :, 3);
    for i = 1:size(C, 1), C(i, i, :) = NaN; end
end

function sz = labelSizes(As, labs)
    sz = nan(1, numel(labs));
    for k = 1:numel(labs)
        v = [];
        for s = 1:numel(As)
            A = As{s};
            if isfield(A, 'sizes') && istable(A.sizes) && height(A.sizes) > 0
                v = [v; A.sizes.sizePx(strcmp(A.sizes.animal, labs{k})) / A.pxPerMm]; %#ok<AGROW>
            end
        end
        v = v(isfinite(v)); if ~isempty(v), sz(k) = median(v); end
    end
end

function c = histc_(v, ed)
    c = zeros(1, numel(ed));
    for k = 1:numel(ed), c(k) = sum(v == ed(k)); end
end

function r = spearman_(x, y)
    ok = isfinite(x) & isfinite(y); x = x(ok); y = y(ok);
    if numel(x) < 3, r = NaN; return; end
    [~, ix] = sort(x); rx(ix) = 1:numel(x); [~, iy] = sort(y); ry(iy) = 1:numel(y);
    c = corrcoef(rx, ry); r = c(1, 2);
end

function spd = speed2s(t, X, Y)
    n = numel(t); spd = nan(size(X));
    lo = zeros(n, 1); hi = lo; j = 1;
    for i = 1:n
        while t(i) - t(j) > 1, j = j + 1; end
        lo(i) = j;
    end
    j = n;
    for i = n:-1:1
        while t(j) - t(i) > 1, j = j - 1; end
        hi(i) = j;
    end
    span = t(hi) - t(lo);
    ok = span >= 1.5 & span <= 2.5;
    d = hypot(X(hi, :) - X(lo, :), Y(hi, :) - Y(lo, :));
    spd(ok, :) = d(ok, :) ./ span(ok);
end

function plotL(L, phN)
    figure('Name', 'Leaders', 'Color', 'w', 'Position', [100 100 1200 380]);
    subplot(1, 3, 1); hold on
    C = L.coupling;
    v = [C.pOtherMoving_focalQuiet, C.pOtherMoving_focalMoving, C.pOtherMoving_focalMoving_near];
    vn = [C.null_focalQuiet, C.null_focalMoving, C.null_near];
    bar(v'); plot((1:3)' + [-0.15 0.15], vn', 'k_', 'MarkerSize', 14, 'LineWidth', 2);
    set(gca, 'XTick', 1:3, 'XTickLabel', {'focal quiet', 'focal moving', 'focal moving, <10 mm'});
    ylabel('P(other animal moving)'); legend(C.phase, 'Box', 'off', 'Location', 'northwest'); title('State coupling (black: shifted)');
    subplot(1, 3, 2); hold on
    Cm = arrayfun(@(g) nmeanv(reshape(L.lagC(:, :, g), 1, [])), 1:size(L.lagC, 3));
    plot(L.lagS, Cm, '-o', 'LineWidth', 1.5); xlabel('lag (s)'); ylabel('P(j moving | i moved) - P(j moving | i quiet)');
    yline(0, ':'); title('Coupling over time (all pairs)');
    subplot(1, 3, 3); hold on
    A = L.perAnimal; m = strcmp(A.phase, 'light'); if ~any(m), m = true(height(A), 1); end
    scatter(A.sizeMm(m), A.leadIndex(m), 40, 'filled');
    text(A.sizeMm(m), A.leadIndex(m), strcat({'  '}, A.animal(m)), 'Interpreter', 'none', 'FontSize', 8);
    xlabel('body size (mm)'); ylabel('lead index'); yline(0, ':'); title('Who leads?');
end

function m = nmean3(C)
    ok = isfinite(C); C(~ok) = 0;
    m = sum(C, 3) ./ sum(ok, 3); m(sum(ok, 3) == 0) = NaN;
end

function m = nmeanv(x)
    x = x(isfinite(x)); if isempty(x), m = NaN; else, m = mean(x); end
end
