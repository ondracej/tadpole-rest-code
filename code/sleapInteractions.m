function R = sleapInteractions(As, varargin)
%SLEAPINTERACTIONS  Interactions between identity-tracked animals (output
%of sleapIndividuals): do neighbours wake resting animals, does waking
%depend on how long the animal had rested (a natural arousal test), and
%does one animal's start of swimming spread to the others?
%
%   R = sleapInteractions({A1, A2x}, 'Names', {'11-09', '19-17'}, ...
%                         'OutFile', [d61 'sleap_interactions.xlsx'])
%
%   1. APPROACH -> WAKE. A resting animal (resting for >= 'MinRestS') is
%      approached when a MOVING neighbour comes within 'ApproachMm' of it,
%      having been farther than that for the previous 'PreS' s, and no other
%      animal is already that close. The resting animal "woke" if within
%      'WinS' s it moved more than 'WakeMm' from where it lay (a distance,
%      so SLEAP jitter during the close pass does not count).
%      Baseline: every 'BaseStepS' s of rest with no animal within
%      2 x ApproachMm from PreS before to WinS after, same wake test.
%      Ratio = observed wakes / wakes expected from the baseline of the same
%      phase and rest-duration bin ('AgeBinsS'); p = Poisson, one-sided.
%      Split by phase, by how long the animal had rested (does deeper rest
%      need a stronger stimulus?), by approacher size (larger than the
%      focal animal by more than 'SizeRatio' or not) and per focal animal.
%   2. ONSET CONTAGION. Start of swimming = the end of a rest bout
%      >= 'MinRestS'. For each start by animal i, every other animal j that
%      was resting then "follows" if it starts within 'FollowS' s. Null:
%      j's timeline shifted by 5-30 min ('NShuffle' times), which keeps slow
%      shared trends. Split by distance between the two at i's start
%      ('NearMm') and by who is larger.
%
%   Options (defaults): 'ApproachMm' 5, 'PreS' 2, 'WinS' 5, 'WakeMm' 3,
%   'MinRestS' 3, 'BaseStepS' 1, 'AgeBinsS' [3 10 30 120 Inf],
%   'SizeRatio' 1.2, 'FollowS' 3, 'NearMm' 10, 'NShuffle' 200,
%   'Names' session names, 'OutFile' xlsx, 'Plot' true.
%   Needs 'PxPerMm' in sleapIndividuals (A.pxPerMm).
    p = inputParser;
    p.addParameter('Names', {});
    p.addParameter('ApproachMm', 5);
    p.addParameter('PreS', 2);
    p.addParameter('WinS', 5);
    p.addParameter('WakeMm', 3);
    p.addParameter('MinRestS', 3);
    p.addParameter('BaseStepS', 1);
    p.addParameter('AgeBinsS', [3 10 30 120 Inf]);
    p.addParameter('SizeRatio', 1.2);
    p.addParameter('FollowS', 3);
    p.addParameter('NearMm', 10);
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
    EV = cell(0, 10); BA = cell(0, 5); FO = cell(0, 14);
    for s = 1:numel(As)
        A = As{s};
        pxmm = A.pxPerMm;
        if isempty(pxmm) || isnan(pxmm), error('sleapInteractions:scale', 'Run sleapIndividuals with PxPerMm.'); end
        thr = A.restSpeedPx;
        Rpx = opt.ApproachMm * pxmm; wakePx = opt.WakeMm * pxmm; nearPx = opt.NearMm * pxmm;
        sz = animalSizes(A);
        for b = 1:numel(A.blocks)
            t = A.blocks(b).t(:); X = A.blocks(b).X; Y = A.blocks(b).Y;
            lab = A.blocks(b).labels; nA = size(X, 2);
            if numel(t) < 100, continue; end
            dtm = median(diff(t));
            ph = interp1(A.phaseT, double(A.phaseV), t, 'nearest', 'extrap');
            spd = speed2s(t, X, Y);
            valid = isfinite(spd);
            rest = spd < thr & valid;
            age = restAge(t, rest, dtm);                       % s at rest so far
            nPre = max(1, round(opt.PreS / dtm)); nWin = max(1, round(opt.WinS / dtm));
            n = numel(t);
            % ---- 1. approaches --------------------------------------------------------
            D = nan(n, nA, nA);
            for i = 1:nA
                for j = 1:nA
                    if i ~= j, D(:, i, j) = hypot(X(:, i) - X(:, j), Y(:, i) - Y(:, j)); end
                end
            end
            for i = 1:nA
                cand = find(rest(:, i) & age(:, i) >= opt.MinRestS);
                cand = cand(cand > nPre & cand <= n - nWin);
                for k = cand(:)'
                    if any(diff(t(k - nPre:k + nWin)) > 3 * dtm), continue; end
                    dk = squeeze(D(k, i, :)); dk(i) = Inf;
                    for j = find(dk(:)' <= Rpx)
                        if ~(spd(k, j) >= thr), continue; end           % approacher must be moving
                        pre = D(k - nPre:k - 1, i, j);
                        if any(~isfinite(pre)) || any(pre <= Rpx), continue; end   % not a new approach
                        others = dk; others(j) = Inf;
                        if any(others <= Rpx), continue; end            % someone else already close
                        [woke, ok] = wakeTest(X, Y, i, k, nWin, wakePx);
                        if ~ok, continue; end
                        % approacher crosses the focal animal's resting spot (where identity swaps happen)
                        swp = any(hypot(X(k + 1:k + nWin, j) - X(k, i), Y(k + 1:k + nWin, j) - Y(k, i)) < wakePx / 2);
                        EV(end + 1, :) = {names{s}, phN{ph(k) + 1}, lab{i}, lab{j}, age(k, i), ...
                                          min(D(k:k + nWin, i, j)) / pxmm, sz(j) / sz(i), woke, t(k), swp}; %#ok<AGROW>
                    end
                end
                % baseline: rest with nobody within 2R from PreS before to WinS after
                step = max(1, round(opt.BaseStepS / dtm));
                for k = cand(1:step:end)'
                    if any(diff(t(k - nPre:k + nWin)) > 3 * dtm), continue; end
                    win = D(k - nPre:k + nWin, i, [1:i - 1, i + 1:nA]);
                    if any(~isfinite(win(:))) || any(win(:) <= 2 * Rpx), continue; end
                    [woke, ok] = wakeTest(X, Y, i, k, nWin, wakePx);
                    if ~ok, continue; end
                    BA(end + 1, :) = {names{s}, phN{ph(k) + 1}, lab{i}, age(k, i), woke}; %#ok<AGROW>
                end
            end
            % ---- 2. onset contagion ---------------------------------------------------
            ons = false(n, nA);
            for a = 1:nA
                k = find(rest(1:end - 1, a) & age(1:end - 1, a) >= opt.MinRestS & ~rest(2:end, a) & valid(2:end, a));
                ons(k + 1, a) = true;
            end
            nF = max(1, round(opt.FollowS / dtm));
            minSh = round(opt.ShiftMinS / dtm); maxSh = round(opt.ShiftMaxS / dtm);
            restOK = rest & age >= opt.MinRestS;
            for i = 1:nA
                ki = find(ons(:, i)); ki = ki(ki <= n - nF);
                if isempty(ki), continue; end
                for j = 1:nA
                    if i == j, continue; end
                    [o, m, dnear] = followCount(ki, ons(:, j), restOK(:, j), nF, D(:, i, j), nearPx);
                    if m < 10, continue; end
                    nul = nan(1, opt.NShuffle); nulN = nul;
                    if n > 2 * maxSh + 10
                        for q = 1:opt.NShuffle
                            sh = (2 * (rand < 0.5) - 1) * (minSh + randi(max(1, maxSh - minSh)));
                            [o2, m2, d2] = followCount(ki, circshift(ons(:, j), sh), circshift(restOK(:, j), sh), ...
                                                       nF, D(:, i, j), nearPx);
                            nul(q) = o2 / max(1, m2);
                            nulN(q) = d2.o / max(1, d2.m);
                        end
                    end
                    phI = ph(ki);
                    FO(end + 1, :) = {names{s}, lab{i}, lab{j}, sz(i) / sz(j), m, o, o / m, nmean(nul), ...
                                      nmean(nul >= o / m), dnear.m, dnear.o, dnear.o / max(1, dnear.m), ...
                                      mean(nulN), mean(phI == 0)}; %#ok<AGROW>
                end
            end
        end
    end
    % ---- tables ----------------------------------------------------------------------
    TE = cell2table(EV, 'VariableNames', {'session', 'phase', 'focal', 'approacher', 'restedS', ...
                    'closestMm', 'sizeApproacherOverFocal', 'woke', 'tS', 'possibleSwap'});
    TB = cell2table(BA, 'VariableNames', {'session', 'phase', 'focal', 'restedS', 'woke'});
    TF = cell2table(FO, 'VariableNames', {'session', 'leader', 'follower', 'sizeLeaderOverFollower', ...
                    'leaderStarts', 'follows', 'pFollow', 'pFollowNull', 'pShuffle', 'startsNear', 'followsNear', ...
                    'pFollowNear', 'pFollowNearNull', 'fracStartsDark'});
    if isempty(TE) || isempty(TB)
        warning('sleapInteractions:none', 'No approaches or no baseline found: check ApproachMm and the tracks.');
    end
    edges = opt.AgeBinsS;
    binOf = @(x) discretize(x, edges);
    TE.ageBin = binOf(TE.restedS); TB.ageBin = binOf(TB.restedS);
    % baseline probability per phase x rest-duration bin
    pB = nan(2, numel(edges) - 1); nB = pB;
    for q = 1:2
        for a = 1:numel(edges) - 1
            m = strcmp(TB.phase, phN{q}) & TB.ageBin == a;
            nB(q, a) = sum(m); if nB(q, a) >= 20, pB(q, a) = mean(TB.woke(m)); end
        end
    end
    TE.pBaseline = nan(height(TE), 1);
    for r = 1:height(TE)
        q = find(strcmp(phN, TE.phase{r})); a = TE.ageBin(r);
        if isfinite(a), TE.pBaseline(r) = pB(q, a); end
    end
    % summary rows: obs / expected
    rows = {};
    addRow = @(lbl, m) rowStats(lbl, TE.woke(m), TE.pBaseline(m));
    ok = isfinite(TE.pBaseline);
    rows(end + 1, :) = addRow('all', ok);
    for q = 1:2, rows(end + 1, :) = addRow(phN{q}, ok & strcmp(TE.phase, phN{q})); end %#ok<AGROW>
    for q = 1:2
        for a = 1:numel(edges) - 1
            rows(end + 1, :) = addRow(sprintf('%s, rested %g-%g s', phN{q}, edges(a), edges(a + 1)), ...
                                      ok & strcmp(TE.phase, phN{q}) & TE.ageBin == a); %#ok<AGROW>
        end
    end
    big = TE.sizeApproacherOverFocal > opt.SizeRatio;
    for q = 1:2
        rows(end + 1, :) = addRow(sprintf('%s, approacher larger', phN{q}), ok & strcmp(TE.phase, phN{q}) & big); %#ok<AGROW>
        rows(end + 1, :) = addRow(sprintf('%s, approacher not larger', phN{q}), ok & strcmp(TE.phase, phN{q}) & ~big); %#ok<AGROW>
    end
    % approaches whose path crossed the resting spot dropped (woken or not):
    % removes passes where an identity swap could fake a wake
    for q = 1:2
        m = ok & strcmp(TE.phase, phN{q}) & ~TE.possibleSwap;
        rows(end + 1, :) = addRow(sprintf('%s, without possible swaps', phN{q}), m); %#ok<AGROW>
    end
    dEd = [0 opt.ApproachMm * [0.4 0.7 1]];                       % closest distance during the pass
    for q = 1:2
        for a = 1:3
            rows(end + 1, :) = addRow(sprintf('%s, closest %.1f-%.1f mm', phN{q}, dEd(a), dEd(a + 1)), ...
                ok & strcmp(TE.phase, phN{q}) & TE.closestMm >= dEd(a) & TE.closestMm < dEd(a + 1)); %#ok<AGROW>
        end
    end
    vnS = {'approaches', 'woke', 'pWake', 'pBaseline', 'pAttributable', 'expectedWakes', 'ratioObsExp', 'pPoisson'};
    TS = cell2table(rows, 'VariableNames', [{'subset'}, vnS]);
    % baseline table
    rowsB = {};
    for q = 1:2
        for a = 1:numel(edges) - 1
            rowsB(end + 1, :) = {phN{q}, sprintf('%g-%g', edges(a), edges(a + 1)), nB(q, a), pB(q, a)}; %#ok<AGROW>
        end
    end
    TBs = cell2table(rowsB, 'VariableNames', {'phase', 'restedS', 'baselineSamples', 'pWakeBaseline'});
    % per focal animal
    rowsA = cell(0, 11);
    fa = unique(TE.focal);
    for k = 1:numel(fa)
        for q = 1:2
            m = ok & strcmp(TE.focal, fa{k}) & strcmp(TE.phase, phN{q});
            if ~any(m), continue; end
            r = addRow('', m);
            rowsA(end + 1, :) = [{fa{k}, phN{q}, nmedian(TE.sizeApproacherOverFocal(m))}, r(2:end)]; %#ok<AGROW>
        end
    end
    TA = cell2table(rowsA, 'VariableNames', [{'focal', 'phase', 'medianSizeApproacherOverFocal'}, vnS]);
    % ---- print -----------------------------------------------------------------------
    fprintf('\n=== APPROACH -> WAKE (approach < %g mm by a moving animal; woke = moved > %g mm within %g s) ===\n', ...
            opt.ApproachMm, opt.WakeMm, opt.WinS);
    fprintf('Baseline (no animal within %g mm):\n', 2 * opt.ApproachMm); disp(TBs)
    disp(TS)
    fprintf('Per focal animal:\n'); disp(TA)
    % dark vs light per animal: share woken beyond baseline
    ad = nan(numel(fa), 2);
    for k = 1:numel(fa)
        for q = 1:2
            r = strcmp(TA.focal, fa{k}) & strcmp(TA.phase, phN{q});
            if any(r), ad(k, q) = TA.pAttributable(r); end
        end
    end
    okA = all(isfinite(ad), 2);
    if sum(okA) >= 3
        dd = ad(okA, 1) - ad(okA, 2);
        fprintf(['pAttributable = share of approached animals woken beyond baseline, (pWake - pBaseline) / (1 - pBaseline).\n', ...
                 'Dark %.2f vs light %.2f (mean of %d animals); higher in the dark in %d of %d (sign test p = %.3g)\n'], ...
                mean(ad(okA, 1)), mean(ad(okA, 2)), sum(okA), sum(dd > 0), sum(okA), signTest(dd));
    end
    fprintf('\n=== ONSET CONTAGION (j starts within %g s of i; null = j shifted 5-30 min) ===\n', opt.FollowS);
    if ~isempty(TF)
        fprintf('All pairs: P(follow) %.3f vs null %.3f; pairs above null (p < 0.05): %d of %d\n', ...
                sum(TF.follows) / sum(TF.leaderStarts), nmean(TF.pFollowNull), sum(TF.pShuffle < 0.05), height(TF));
        fprintf('Within %g mm at the start: P(follow) %.3f vs null %.3f (%d starts)\n', opt.NearMm, ...
                sum(TF.followsNear) / max(1, sum(TF.startsNear)), nmean(TF.pFollowNearNull), sum(TF.startsNear));
        bl = TF.sizeLeaderOverFollower > opt.SizeRatio; sm = TF.sizeLeaderOverFollower < 1 / opt.SizeRatio;
        fprintf('Leader larger: P %.3f (null %.3f); leader smaller: P %.3f (null %.3f)\n', ...
                sum(TF.follows(bl)) / max(1, sum(TF.leaderStarts(bl))), nmean(TF.pFollowNull(bl)), ...
                sum(TF.follows(sm)) / max(1, sum(TF.leaderStarts(sm))), nmean(TF.pFollowNull(sm)));
    end
    R.events = TE; R.baselineSamples = TB; R.baseline = TBs; R.summary = TS; R.perFocal = TA; R.follow = TF; R.options = opt;
    if ~isempty(opt.OutFile)
        try
            writetable(TS, opt.OutFile, 'Sheet', 'approach summary');
            writetable(TBs, opt.OutFile, 'Sheet', 'baseline');
            writetable(TA, opt.OutFile, 'Sheet', 'per focal animal');
            writetable(TF, opt.OutFile, 'Sheet', 'onset contagion');
            writetable(TE, opt.OutFile, 'Sheet', 'approach events');
            fprintf('Saved %s\n', opt.OutFile);
        catch err, fprintf('Could not save: %s\n', err.message);
        end
    end
    if opt.Plot, plotR(R, pB, edges, phN, opt); end
end


% =========================================================================
function sz = animalSizes(A)
    lab = A.blocks(1).labels; sz = ones(1, numel(lab));
    if isfield(A, 'sizes') && istable(A.sizes) && height(A.sizes) > 0
        for a = 1:numel(lab)
            v = A.sizes.sizePx(strcmp(A.sizes.animal, lab{a}));
            v = v(isfinite(v)); if ~isempty(v), sz(a) = median(v); end
        end
    end
end

function [woke, ok] = wakeTest(X, Y, i, k, nWin, wakePx)
    xs = X(k + 1:k + nWin, i); ys = Y(k + 1:k + nWin, i);
    f = isfinite(xs);
    ok = isfinite(X(k, i)) && mean(f) >= 0.8;
    woke = ok && max(hypot(xs(f) - X(k, i), ys(f) - Y(k, i))) > wakePx;
end

function age = restAge(t, rest, dtm)
    age = zeros(size(rest));
    for a = 1:size(rest, 2)
        for k = 2:numel(t)
            if rest(k, a)
                if rest(k - 1, a) && t(k) - t(k - 1) <= 3 * dtm, age(k, a) = age(k - 1, a) + (t(k) - t(k - 1));
                else, age(k, a) = 0; end
            end
        end
    end
end

function [o, m, dn] = followCount(ki, onsJ, restJ, nF, Dij, nearPx)
% trials: i starts while j rests; success: j starts within nF samples
    o = 0; m = 0; dn = struct('o', 0, 'm', 0);
    n = numel(onsJ);
    for k = ki(:)'
        if k > n - nF || ~restJ(k - 1), continue; end
        f = any(onsJ(k + 1:k + nF));
        m = m + 1; o = o + f;
        if isfinite(Dij(k)) && Dij(k) <= nearPx, dn.m = dn.m + 1; dn.o = dn.o + f; end
    end
end

function p = poissUpper(k, lam)
% P(X >= k), X ~ Poisson(lam)
    if ~isfinite(lam) || lam <= 0, p = NaN; return; end
    if k <= 0, p = 1; else, p = gammainc(lam, k); end
end

function spd = speed2s(t, X, Y)
% Displacement from t-1 s to t+1 s / time between (as sleapIndividuals).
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

function plotR(R, pB, edges, phN, opt)
    figure('Name', 'Interactions', 'Color', 'w', 'Position', [100 100 1200 380]);
    nb = numel(edges) - 1;
    lbl = arrayfun(@(a) sprintf('%g-%g', edges(a), edges(a + 1)), 1:nb, 'UniformOutput', false);
    cols = [0.25 0.25 0.55; 0.85 0.6 0.1];
    subplot(1, 3, 1); hold on
    for q = 1:2
        pe = nan(1, nb);
        for a = 1:nb
            m = strcmp(R.events.phase, phN{q}) & R.events.ageBin == a;
            if sum(m) >= 5, pe(a) = mean(R.events.woke(m)); end
        end
        plot(1:nb, pe, '-o', 'Color', cols(q, :), 'LineWidth', 1.5, 'MarkerFaceColor', cols(q, :));
        plot(1:nb, pB(q, :), '--', 'Color', cols(q, :));
    end
    set(gca, 'XTick', 1:nb, 'XTickLabel', lbl); xlabel('rested before (s)'); ylabel('P(moved away)');
    legend({'dark, approached', 'dark, alone', 'light, approached', 'light, alone'}, 'Location', 'best', 'Box', 'off');
    title(sprintf('Woken by a neighbour (< %g mm)', opt.ApproachMm));
    subplot(1, 3, 2); hold on
    S = R.summary; k = find(contains(S.subset, 'approacher'));
    bar(S.ratioObsExp(k)); set(gca, 'XTick', 1:numel(k), 'XTickLabel', S.subset(k), 'XTickLabelRotation', 30);
    yline(1, ':'); ylabel('wakes observed / expected'); title('By approacher size');
    subplot(1, 3, 3)
    F = R.follow;
    if ~isempty(F)
        scatter(F.pFollowNull, F.pFollow, 25 + 10 * F.sizeLeaderOverFollower, log(F.sizeLeaderOverFollower), 'filled');
        hold on; mx = max([F.pFollow; F.pFollowNull; 0.01]); plot([0 mx], [0 mx], 'k:');
        xlabel('P(follow), shifted'); ylabel('P(follow), observed'); colorbar; title('Onset contagion (colour: log size ratio)');
    end
end

function m = nmean(x), x = x(isfinite(x)); if isempty(x), m = NaN; else, m = mean(x); end, end
function m = nsum(x), m = sum(x(isfinite(x))); end
function m = nmedian(x), x = x(isfinite(x)); if isempty(x), m = NaN; else, m = median(x); end, end

function r = rowStats(lbl, w, pb)
    n = numel(w); o = sum(w); ex = sum(pb);
    pw = o / max(1, n); pbm = ex / max(1, n);
    if n == 0, pw = NaN; pbm = NaN; end
    r = {lbl, n, o, pw, pbm, (pw - pbm) / (1 - pbm), ex, o / ex, poissUpper(o, ex)};
end

function p = signTest(d)
    d = d(d ~= 0 & isfinite(d)); n = numel(d);
    if n == 0, p = NaN; return; end
    k = min(sum(d > 0), sum(d < 0));
    p = min(1, 2 * sum(arrayfun(@(i) nchoosek(n, i), 0:k)) / 2 ^ n);
end
