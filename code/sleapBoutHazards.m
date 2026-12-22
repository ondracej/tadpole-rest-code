function H = sleapBoutHazards(As, varargin)
%SLEAPBOUTHAZARDS  Does neighbour disturbance explain why the 6-animal group
%rests less in the dark? Splits each animal's rest into how often rest
%bouts START (per hour awake) and how often they END (per hour at rest),
%counts the bout ends caused by approaching neighbours, and recomputes rest
%without them.
%
%   H = sleapBoutHazards({A1, A2x}, 'Names', {'11-09', '19-17'}, ...
%                        'OutFile', [d61 'sleap_bout_hazards.xlsx'])
%
%   Per animal and phase (sessions pooled):
%   kOn   = rest-bout starts per hour not at rest   (how readily it settles)
%   kOff  = rest-bout ends per hour at rest          (how readily rest breaks)
%   rest  = time in rest bouts; two-state check: kOn / (kOn + kOff)
%   Approach = a MOVING neighbour comes within 'ApproachMm' of the resting
%   animal, having been farther for 'PreS' s (as sleapInteractions). After
%   each approach, the next 'WinS' s of the bout are "at risk".
%   kOff0 = baseline end rate: bout time with no animal within 2 x ApproachMm
%           from PreS before to WinS after.
%   neighbour-caused ends = ends in at-risk time - kOff0 x at-risk time
%   kOffSpont = (ends - neighbour-caused ends) / rest hours
%   restNoNeighbour = kOn / (kOn + kOffSpont): rest if neighbours had not
%           broken any bout (bout starts unchanged)
%   Also: kOn when a neighbour is near (< 'NearMm') vs none within 'FarMm'
%   (do swimming neighbours keep an animal from settling?).
%   Dark vs light: sign tests across animals.
%   Rest = speed < rest threshold (A.restSpeedPx); bouts >= 'MinBoutS'.
    p = inputParser;
    p.addParameter('Names', {});
    p.addParameter('ApproachMm', 5);
    p.addParameter('PreS', 2);
    p.addParameter('WinS', 5);
    p.addParameter('MinBoutS', 3);
    p.addParameter('NearMm', 10);
    p.addParameter('FarMm', 20);
    p.addParameter('OutFile', '');
    p.parse(varargin{:}); opt = p.Results;
    if ~iscell(As), As = {As}; end
    phN = {'dark', 'light'};
    allLab = {};
    for s = 1:numel(As), allLab = union(allLab, As{s}.blocks(1).labels, 'stable'); end
    nL = numel(allLab);
    % accumulators [animal, phase]
    Z = zeros(nL, 2);
    tRest = Z; tAwake = Z; nStart = Z; nEnd = Z;
    tRisk = Z; nEndRisk = Z; tBase = Z; nEndBase = Z; nAppr = Z;
    tAwNear = Z; nStNear = Z; tAwFar = Z; nStFar = Z;
    for s = 1:numel(As)
        A = As{s}; pxmm = A.pxPerMm; thr = A.restSpeedPx;
        Rpx = opt.ApproachMm * pxmm; nearPx = opt.NearMm * pxmm; farPx = opt.FarMm * pxmm;
        for b = 1:numel(A.blocks)
            t = A.blocks(b).t(:); X = A.blocks(b).X; Y = A.blocks(b).Y;
            if numel(t) < 100, continue; end
            [~, loc] = ismember(A.blocks(b).labels, allLab);
            n = numel(t); nA = size(X, 2); dtm = median(diff(t));
            ph = interp1(A.phaseT, double(A.phaseV), t, 'nearest', 'extrap');
            spd = speed2s(t, X, Y);
            valid = isfinite(spd);
            rest = spd < thr & valid;
            gap = [true; diff(t) > 3 * dtm];                  % a new segment starts here
            nPre = max(1, round(opt.PreS / dtm)); nWin = max(1, round(opt.WinS / dtm));
            for i = 1:nA
                inB = boutMask(rest(:, i), valid(:, i), gap, t, opt.MinBoutS);   % samples inside bouts >= MinBoutS
                % distances to the others
                D = inf(n, nA);
                for j = 1:nA
                    if j ~= i, D(:, j) = hypot(X(:, i) - X(:, j), Y(:, i) - Y(:, j)); end
                end
                D(isnan(D)) = Inf;
                nearest = min(D, [], 2);
                % approach onsets while i is in a bout
                risk = false(n, 1);
                for j = 1:nA
                    if j == i, continue; end
                    dj = D(:, j);
                    inR = dj <= Rpx;
                    k = find(inR & inB & spd(:, j) >= thr);
                    for kk = k(:)'
                        if kk <= nPre || any(dj(kk - nPre:kk - 1) <= Rpx), continue; end
                        risk(kk + 1:min(n, kk + nWin)) = true;
                        q = ph(kk) + 1; nAppr(loc(i), q) = nAppr(loc(i), q) + 1;
                    end
                end
                risk = risk & inB;
                % baseline: nobody within 2R from PreS before to WinS after
                far2 = nearest > 2 * Rpx;
                cf = cumsum([0; ~far2]);
                lo = max(1, (1:n)' - nPre); hi = min(n, (1:n)' + nWin);
                clear_ = (cf(hi + 1) - cf(lo)) == 0;
                base = inB & clear_ & ~risk;
                % bout ends (last sample of a bout) and starts (first sample)
                % a start not at a segment start and not right after an untracked sample (a bout that
                % resumes after a tracking loss is not a new start; its end before the loss is not counted either)
                st = inB & [true; ~inB(1:end - 1)] & ~gap & [false; valid(1:end - 1, i)];
                en = inB & [~inB(2:end); true] & [~gap(2:end); false] & [valid(2:end, i); false];
                awake = valid(:, i) & ~inB;
                for q = 1:2
                    m = ph == q - 1;
                    tRest(loc(i), q) = tRest(loc(i), q) + sum(inB & m) * dtm;
                    tAwake(loc(i), q) = tAwake(loc(i), q) + sum(awake & m) * dtm;
                    nStart(loc(i), q) = nStart(loc(i), q) + sum(st & m);
                    nEnd(loc(i), q) = nEnd(loc(i), q) + sum(en & m);
                    tRisk(loc(i), q) = tRisk(loc(i), q) + sum(risk & m) * dtm;
                    nEndRisk(loc(i), q) = nEndRisk(loc(i), q) + sum(en & risk & m);
                    tBase(loc(i), q) = tBase(loc(i), q) + sum(base & m) * dtm;
                    nEndBase(loc(i), q) = nEndBase(loc(i), q) + sum(en & base & m);
                    % settling with a neighbour near vs none around (sample before the start)
                    prevAw = [false; awake(1:end - 1)];
                    stN = st & prevAw & [Inf; nearest(1:end - 1)] < nearPx;
                    stF = st & prevAw & [0; nearest(1:end - 1)] > farPx;
                    tAwNear(loc(i), q) = tAwNear(loc(i), q) + sum(awake & m & nearest < nearPx) * dtm;
                    tAwFar(loc(i), q) = tAwFar(loc(i), q) + sum(awake & m & nearest > farPx) * dtm;
                    nStNear(loc(i), q) = nStNear(loc(i), q) + sum(stN & m);
                    nStFar(loc(i), q) = nStFar(loc(i), q) + sum(stF & m);
                end
            end
        end
    end
    hr = @(x) x / 3600;
    kOn = nStart ./ hr(tAwake); kOff = nEnd ./ hr(tRest);
    kOff0 = nEndBase ./ hr(tBase);
    caused = nEndRisk - kOff0 .* hr(tRisk);
    kOffSp = (nEnd - caused) ./ hr(tRest);
    restObs = tRest ./ (tRest + tAwake);
    rest2 = kOn ./ (kOn + kOff); rest0 = kOn ./ (kOn + kOffSp);
    kOnNear = nStNear ./ hr(tAwNear); kOnFar = nStFar ./ hr(tAwFar);
    rows = {};
    for i = 1:nL
        for q = 1:2
            if tRest(i, q) + tAwake(i, q) < 600, continue; end
            rows(end + 1, :) = {allLab{i}, phN{q}, hr(tRest(i, q) + tAwake(i, q)), 100 * restObs(i, q), 100 * rest2(i, q), ...
                kOn(i, q), kOff(i, q), 3600 / max(eps, kOff(i, q)), nAppr(i, q) / hr(tRest(i, q)), kOff0(i, q), ...
                nEndRisk(i, q) / max(eps, hr(tRisk(i, q))), 100 * caused(i, q) / max(1, nEnd(i, q)), kOffSp(i, q), ...
                100 * rest0(i, q), kOnNear(i, q), kOnFar(i, q)}; %#ok<AGROW>
        end
    end
    T = cell2table(rows, 'VariableNames', {'animal', 'phase', 'hours', 'restPct', 'restPctTwoState', ...
        'boutStartsPerAwakeH', 'boutEndsPerRestH', 'meanBoutS', 'approachesPerRestH', 'endsPerRestH_alone', ...
        'endsPerRestH_afterApproach', 'pctEndsCausedByNeighbours', 'endsPerRestH_spontaneous', ...
        'restPctWithoutNeighbourEnds', 'startsPerAwakeH_neighbourNear', 'startsPerAwakeH_noneAround'});
    % ---- dark vs light -------------------------------------------------------------------
    metrics = {'restPct', 'boutStartsPerAwakeH', 'boutEndsPerRestH', 'approachesPerRestH', ...
               'pctEndsCausedByNeighbours', 'endsPerRestH_spontaneous', 'restPctWithoutNeighbourEnds', ...
               'startsPerAwakeH_neighbourNear', 'startsPerAwakeH_noneAround'};
    rowsC = {};
    for mI = 1:numel(metrics)
        v = nan(nL, 2);
        for i = 1:nL
            for q = 1:2
                r = strcmp(T.animal, allLab{i}) & strcmp(T.phase, phN{q});
                if any(r), v(i, q) = T.(metrics{mI})(r); end
            end
        end
        ok = all(isfinite(v), 2); d = v(ok, 1) - v(ok, 2);
        rowsC(end + 1, :) = {metrics{mI}, mean(v(ok, 1)), mean(v(ok, 2)), sum(d > 0), sum(ok), signTest(d)}; %#ok<AGROW>
    end
    TC = cell2table(rowsC, 'VariableNames', {'measure', 'dark', 'light', 'animalsHigherInDark', 'animals', 'pSign'});
    % share of the dark-light rest difference removed
    dObs = TC.dark(strcmp(TC.measure, 'restPct')) - TC.light(strcmp(TC.measure, 'restPct'));
    d0 = TC.dark(strcmp(TC.measure, 'restPctWithoutNeighbourEnds')) - TC.light(strcmp(TC.measure, 'restPctWithoutNeighbourEnds'));
    fprintf('\n=== REST BOUT STARTS AND ENDS, AND ENDS CAUSED BY NEIGHBOURS (approach < %g mm, %g s at risk) ===\n', ...
            opt.ApproachMm, opt.WinS);
    disp(T)
    fprintf('=== DARK vs LIGHT across animals (means; sign test) ===\n'); disp(TC)
    fprintf(['Rest dark - light: %+.1f percentage points observed; %+.1f without neighbour-caused bout ends ', ...
             '(two-state estimate with bout starts unchanged).\n'], dObs, d0);
    fprintf(['  restPctTwoState should be close to restPct (check of the two-state model).\n', ...
             '  If bout STARTS differ between phases but ends do not, neighbours breaking rest cannot explain the reversal;\n', ...
             '  compare startsPerAwakeH_neighbourNear vs _noneAround for an effect of neighbours on settling.\n']);
    H.perAnimal = T; H.darkVsLight = TC; H.restDiffObserved = dObs; H.restDiffWithoutNeighbours = d0; H.options = opt;
    if ~isempty(opt.OutFile)
        try
            writetable(T, opt.OutFile, 'Sheet', 'per animal');
            writetable(TC, opt.OutFile, 'Sheet', 'dark vs light');
            fprintf('Saved %s\n', opt.OutFile);
        catch err, fprintf('Could not save: %s\n', err.message);
        end
    end
end


% =========================================================================
function inB = boutMask(rest, valid, gap, t, minS)
% samples inside rest runs of at least minS s (runs end at gaps)
    r = rest & valid; n = numel(r); inB = false(n, 1);
    k = 1;
    while k <= n
        if ~r(k), k = k + 1; continue; end
        e = k;
        while e < n && r(e + 1) && ~gap(e + 1), e = e + 1; end
        if t(e) - t(k) + median(diff(t)) >= minS, inB(k:e) = true; end
        k = e + 1;
    end
end

function p = signTest(d)
    d = d(d ~= 0 & isfinite(d)); n = numel(d);
    if n == 0, p = NaN; return; end
    k = min(sum(d > 0), sum(d < 0));
    p = min(1, 2 * sum(arrayfun(@(i) nchoosek(n, i), 0:k)) / 2 ^ n);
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
