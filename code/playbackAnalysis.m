function P = playbackAnalysis(files, varargin)
%PLAYBACKANALYSIS  Responses to sound playbacks, pooled over recordings.
%
%   P = playbackAnalysis({'night1/events.mat', 'night2/events.mat'})
%   P = playbackAnalysis(files, 'SwimPx', 8, 'RespWin', 3)
%
%   Input: events.mat files from groupActivity(..., 'Events', true) - one per
%   recording (same animals / setup can be pooled). Each holds, for every
%   sound and its matched control times (same phase, no sound), drift
%   samples every 0.5 s around the event: every detected animal followed
%   for 1 s / 3 s and classed still / drifting / swimming.
%
%   1. GROUP RESPONSE: fraction of followed animals swimming around the
%      event (sound vs. control), per phase. Response = mean in
%      [0, RespWin) minus mean in [-BaseWin, -1] (a sample's swimming class
%      looks 1 s ahead).
%   2. AROUSAL OF RESTING ANIMALS (individual level, no identities needed
%      over long times): every animal that is STILL just before the event
%      (no movement in the 3 s up to the event). For it:
%        - how long it had already been still (going back sample by sample:
%          an animal within 'SamePx' of the same spot, classed still; gaps of
%          up to 'MaxGap' s where it was not detected are bridged), capped
%          at the window length
%        - whether it WOKE: started swimming from that spot within
%          'RespWin' s after the event (an animal within 'WakePx' of the
%          spot classed swimming)
%      P(woke) after sounds vs. after control times, overall and by how
%      long the animal had been resting. Reduced responsiveness after
%      longer rest is a behavioural criterion of sleep.
%   3. FREEZING OF ACTIVE ANIMALS: every animal swimming or moving in place
%      just before the event (last sample at <= -3 s); froze = the animal
%      found where it was followed to is still in the 3 s after the event.
%      P(froze) after sounds vs. control times vs. the same events
%      PreCtrl s before. Needs events.mat from the current groupActivity
%      (in-place class).
%
%   Options
%     'SwimPx'   re-classify with this swimming threshold (px in 1 s, same
%                for both phases; default 8). [] = as recorded
%     'StillPx'  still = less than this in 3 s (default 4)
%     'InPlacePx'  (or [dark light]) in place (back and forth, no net displacement): path over
%                3 s longer than this (default 7; needs events.mat from the
%                current groupActivity, with 0.5-s steps)
%     'InPlaceIsRest'  count animals moving in place as resting (default
%                false: resting = still only)
%     'RespWin'  s after the event (default 3)
%     'BaseWin'  s before the event for the baseline (default 20)
%     'SamePx'   same resting animal if within this distance (default 6)
%     'WakePx'   a swimmer within this distance of the resting spot counts
%                as that animal waking (default 12)
%     'MaxGap'   bridge gaps in detection of up to this many s (default 1.5)
%     'RestBins' edges of rest duration bins in s (default [0 5 10 20 Inf])
%     'PreCtrl'  second control: the same sound events this many s before
%                the sound (default -10): same night, time and animals, but no
%                sound yet - controls for sounds falling at special times
%                (e.g. shortly after lights-on)
%     'LateWin'  later response window for the group, s (default [3 15]);
%                reported as exploratory
%     'PlotBin'    s per bin for the group plot (default 1; 0 = every sample);
%                shading = s.e.m. over events. Plot only, not the statistics.
%     'BodyScale'  animal size relative to the 10-animal groups (default 1);
%                SwimPx, StillPx, SamePx, WakePx you do not set are scaled
%                with it (use the same value as in groupActivity)
%     'OutFolder'  default 'playbackAnalysis_results'
%     'Plot'     default true

    p = inputParser;
    p.addParameter('SwimPx', 8);
    p.addParameter('StillPx', 4);
    p.addParameter('InPlacePx', 7);
    p.addParameter('InPlaceIsRest', false);
    p.addParameter('RespWin', 3);
    p.addParameter('BaseWin', 20);
    p.addParameter('SamePx', 6);
    p.addParameter('WakePx', 12);
    p.addParameter('MaxGap', 1.5);
    p.addParameter('RestBins', [0 5 10 20 Inf]);
    p.addParameter('PreCtrl', -10);
    p.addParameter('LateWin', [3 15]);
    p.addParameter('OutFolder', 'playbackAnalysis_results');
    p.addParameter('Plot', true);
    p.addParameter('PlotBin', 1);
    p.addParameter('BodyScale', 1);
    p.parse(varargin{:});
    opt = p.Results;
    if opt.BodyScale ~= 1                          % larger animals: scale px settings
        for nm = {'SwimPx', 'StillPx', 'SamePx', 'WakePx', 'InPlacePx'}
            if any(strcmp(p.UsingDefaults, nm{1})) && ~isempty(opt.(nm{1}))
                opt.(nm{1}) = round(opt.(nm{1}) * opt.BodyScale);
            end
        end
        fprintf('BodyScale %g: SwimPx %g, StillPx %g, SamePx %g, WakePx %g, InPlacePx %s px\n', ...
                opt.BodyScale, opt.SwimPx, opt.StillPx, opt.SamePx, opt.WakePx, mat2str(opt.InPlacePx));
    end
    if ischar(files), files = {files}; end
    if ~exist(opt.OutFolder, 'dir'), mkdir(opt.OutFolder); end

    % ---- load and pool ----------------------------------------------------
    Ev = [];
    for f = 1:numel(files)
        tmp = load(files{f});
        e = tmp.events;
        [e.recording] = deal(f);
        fprintf('%s: %d sounds, %d controls\n', files{f}, sum(strcmp({e.type}, 'sound')), ...
                sum(strcmp({e.type}, 'control')));
        Ev = [Ev; e(:)]; %#ok<AGROW>
    end
    if ~isempty(opt.SwimPx)
        for e = 1:numel(Ev), Ev(e).samples = reclass(Ev(e).samples, opt); end
    end
    isS = strcmp({Ev.type}, 'sound')';
    ph = [Ev.phase]';

    % ---- 1. group response -------------------------------------------------
    rel = unique([Ev.rel]);
    F = nan(numel(Ev), numel(rel));
    for e = 1:numel(Ev)
        s = Ev(e).samples;
        [tf, loc] = ismember(Ev(e).rel, rel);
        nn = [s(tf).n]; fr = [s(tf).nSwim] ./ max(nn, 1);
        fr(nn == 0) = NaN;                                % no animal followed: no information
        F(e, loc(tf)) = fr;
    end
    % each sample's class looks 1 s (swimming) ahead: the baseline must end
    % 1 s before the event, the response starts at the event
    base = rel >= -opt.BaseWin & rel <= -1; resp = rel >= 0 & rel < opt.RespWin;
    R = meanRows(F(:, resp)) - meanRows(F(:, base));
    late = rel >= opt.LateWin(1) & rel < opt.LateWin(2);
    RL = meanRows(F(:, late)) - meanRows(F(:, base));
    P.rel = rel; P.fracSwim = F; P.response = R; P.responseLate = RL; P.isSound = isS; P.phase = ph;
    names = {'dark', 'light'};
    if isempty(opt.SwimPx), swTxt = 'as recorded'; else, swTxt = sprintf('> %g px in 1 s', opt.SwimPx); end
    fprintf(['\n1. GROUP RESPONSE (fraction swimming, %g s after vs. %g s before; swimming %s)\n', ...
             '   %-5s %8s %10s %16s %16s %8s\n'], opt.RespWin, opt.BaseWin, swTxt, ...
            'Phase', 'sounds', 'controls', 'sound response', 'control resp.', 'p');
    for q = [0 1]
        ms = isS & ph == q; mc = ~isS & ph == q;
        if sum(ms) < 2, continue; end
        pv = rankSumP(R(ms), R(mc));
        P.group.(names{q + 1}) = struct('nSound', sum(ms), 'nControl', sum(mc), ...
            'sound', meanF(R(ms)), 'control', meanF(R(mc)), 'p', pv);
        fprintf('   %-5s %8d %10d %+15.3f %+15.3f %8.2g\n', names{q + 1}, sum(ms), sum(mc), ...
                meanF(R(ms)), meanF(R(mc)), pv);
    end

    fprintf(['   Later window %g-%g s (EXPLORATORY, e.g. freezing after the sound):\n'], ...
            opt.LateWin(1), opt.LateWin(2));
    for q = [0 1]
        ms = isS & ph == q; mc = ~isS & ph == q;
        if sum(ms) < 2, continue; end
        fprintf('   %-5s %8d %10d %+15.3f %+15.3f %8.2g\n', names{q + 1}, sum(ms), sum(mc), ...
                meanF(RL(ms)), meanF(RL(mc)), rankSumP(RL(ms), RL(mc)));
    end

    % ---- 2. arousal of resting animals --------------------------------------
    % kind: 1 = after the sound, 0 = control time, 2 = same sound event but
    % PreCtrl s BEFORE the sound (same night, time and animals; no sound yet)
    A = struct('event', {}, 'isSound', {}, 'kind', {}, 'phase', {}, 'restFor', {}, 'woke', {});
    for e = 1:numel(Ev)
        refs = 0; kinds = double(isS(e));
        if isS(e), refs = [0, opt.PreCtrl]; kinds = [1, 2]; end
        for r = 1:numel(refs)
            a = restingAnimals(Ev(e), opt, refs(r));
            for j = 1:numel(a.restFor)
                A(end + 1) = struct('event', e, 'isSound', kinds(r) == 1, 'kind', kinds(r), ...
                    'phase', ph(e), 'restFor', a.restFor(j), 'woke', a.woke(j)); %#ok<AGROW>
            end
        end
    end
    P.resting = A;
    fprintf(['\n2. AROUSAL OF RESTING ANIMALS (still just before the event; woke = started swimming ', ...
             'within %g s)\n'], opt.RespWin);
    if isempty(A)
        fprintf('   no resting animals found\n');
    else
        aK = [A.kind]; aS = aK == 1; aP = [A.phase]; aR = [A.restFor]; aW = [A.woke];
        keepK = aK ~= 2;                                     % main table: sound vs control times
        aS2 = aS; aS = aS(keepK); aP2 = aP; aP = aP(keepK); aR = aR(keepK); aW2 = aW; aW = aW(keepK);
        edges = opt.RestBins;
        fprintf('   %-5s %-12s %22s %22s %8s\n', 'Phase', 'resting for', 'P(woke) after sound', ...
                'P(woke) at control', 'p');
        P.arousal = struct('phase', {}, 'bin', {}, 'nSound', {}, 'pSound', {}, ...
                           'nControl', {}, 'pControl', {}, 'p', {});
        for q = [0 1]
            for b = 0:numel(edges) - 1
                if b == 0
                    m = aP == q; lab = 'all';
                else
                    m = aP == q & aR >= edges(b) & aR < edges(b + 1);
                    lab = sprintf('%g-%g s', edges(b), edges(b + 1));
                end
                ns = sum(m & aS); nc = sum(m & ~aS);
                if ns < 3 || nc < 3, continue; end
                ps = mean(aW(m & aS)); pc = mean(aW(m & ~aS));
                pv = fisherP(sum(aW(m & aS)), ns, sum(aW(m & ~aS)), nc);
                P.arousal(end + 1) = struct('phase', names{q + 1}, 'bin', lab, 'nSound', ns, ...
                    'pSound', ps, 'nControl', nc, 'pControl', pc, 'p', pv);
                fprintf('   %-5s %-12s %13.0f%% (n=%4d) %13.0f%% (n=%4d) %8.2g\n', names{q + 1}, ...
                        lab, 100 * ps, ns, 100 * pc, nc, pv);
            end
        end
        % --- the same sound events PreCtrl s before the sound -----------------
        fprintf(['\n   CONTROL 2: the same sound events %g s BEFORE the sound (same night, time and\n', ...
                 '   animals). Resting animals there should wake about as often as at control times.\n', ...
                 '   %-5s %24s %26s %8s\n'], -opt.PreCtrl, 'Phase', 'P(woke) after sound', ...
                'P(woke) same events, before', 'p');
        P.preControl = struct('phase', {}, 'nSound', {}, 'pSound', {}, 'nPre', {}, 'pPre', {}, 'p', {});
        for q = [0 1]
            ms = aK == 1 & aP2 == q; mp = aK == 2 & aP2 == q;
            if sum(ms) < 3 || sum(mp) < 3, continue; end
            pv = fisherP(sum(aW2(ms)), sum(ms), sum(aW2(mp)), sum(mp));
            P.preControl(end + 1) = struct('phase', names{q + 1}, 'nSound', sum(ms), ...
                'pSound', mean(aW2(ms)), 'nPre', sum(mp), 'pPre', mean(aW2(mp)), 'p', pv);
            fprintf('   %-5s %15.0f%% (n=%4d) %17.0f%% (n=%4d) %8.2g\n', names{q + 1}, ...
                    100 * mean(aW2(ms)), sum(ms), 100 * mean(aW2(mp)), sum(mp), pv);
        end
        % --- does the sound effect differ between light and dark? ------------
        % odds ratio (sound vs. reference) in light vs. in dark (Woolf test)
        fprintf('\n   LIGHT vs DARK: is the sound effect on resting animals different?\n');
        refs = {'control times', 0; 'same events before', 2};
        P.interaction = struct('reference', {}, 'orLight', {}, 'orDark', {}, 'ratio', {}, 'p', {});
        for r = 1:2
            lor = nan(1, 2); se2 = nan(1, 2);
            for q = [0 1]
                ms = aK == 1 & aP2 == q; mr = aK == refs{r, 2} & aP2 == q;
                a1 = sum(aW2(ms)) + 0.5; b1 = sum(~aW2(ms)) + 0.5;
                c1 = sum(aW2(mr)) + 0.5; d1 = sum(~aW2(mr)) + 0.5;
                lor(q + 1) = log((a1 / b1) / (c1 / d1)); se2(q + 1) = 1 / a1 + 1 / b1 + 1 / c1 + 1 / d1;
            end
            z = (lor(2) - lor(1)) / sqrt(sum(se2));
            pv = erfc(abs(z) / sqrt(2));
            P.interaction(end + 1) = struct('reference', refs{r, 1}, 'orLight', exp(lor(2)), ...
                'orDark', exp(lor(1)), 'ratio', exp(lor(2) - lor(1)), 'p', pv);
            fprintf(['   vs. %-19s: sound raises the odds of waking %.1fx in the light, %.1fx in ', ...
                     'the dark (difference p = %.2g)\n'], refs{r, 1}, exp(lor(2)), exp(lor(1)), pv);
        end
        fprintf(['   Sleep-like rest: the extra waking after sounds (vs. control) is smaller in the\n', ...
                 '   dark and/or after longer rest. Animals are counted per event; the same animal\n', ...
                 '   can appear in several events, so treat p-values as approximate.\n']);
    end

    % ---- 3. freezing of active animals ---------------------------------------
    F = struct('event', {}, 'kind', {}, 'phase', {}, 'before', {}, 'froze', {});
    for e = 1:numel(Ev)
        refs = 0; kinds = double(isS(e));
        if isS(e), refs = [0, opt.PreCtrl]; kinds = [1, 2]; end
        for r = 1:numel(refs)
            a = activeAnimals(Ev(e), opt, refs(r));
            for j = 1:numel(a.froze)
                F(end + 1) = struct('event', e, 'kind', kinds(r), 'phase', ph(e), ...
                                    'before', a.before(j), 'froze', a.froze(j)); %#ok<AGROW>
            end
        end
    end
    P.active = F;
    fprintf(['\n3. FREEZING OF ACTIVE ANIMALS (swimming or moving in place just before the event;\n', ...
             '   froze = still for the 3 s right after it)\n']);
    if isempty(F)
        fprintf('   no active animals found\n');
    else
        fK = [F.kind]; fP = [F.phase]; fW = [F.froze]; fB = [F.before];
        fprintf('   %-5s %-10s %22s %22s %24s\n', 'Phase', 'before', 'P(froze) after sound', ...
                'P(froze) at control', 'P(froze) same ev. before');
        P.freezing = struct('phase', {}, 'before', {}, 'nSound', {}, 'pSound', {}, 'nControl', {}, ...
                            'pControl', {}, 'pVsControl', {}, 'nPre', {}, 'pPre', {}, 'pVsPre', {});
        grp = {'all', [2 3]; 'swimming', 2; 'in place', 3};
        for q = [0 1]
            for g = 1:size(grp, 1)
                m = fP == q & ismember(fB, grp{g, 2});
                ms = m & fK == 1; mc = m & fK == 0; mp = m & fK == 2;
                if sum(ms) < 3 || sum(mc) < 3, continue; end
                pc = fisherP(sum(fW(ms)), sum(ms), sum(fW(mc)), sum(mc));
                if sum(mp) >= 3, pp = fisherP(sum(fW(ms)), sum(ms), sum(fW(mp)), sum(mp)); else, pp = NaN; end
                P.freezing(end + 1) = struct('phase', names{q + 1}, 'before', grp{g, 1}, ...
                    'nSound', sum(ms), 'pSound', mean(fW(ms)), 'nControl', sum(mc), 'pControl', mean(fW(mc)), ...
                    'pVsControl', pc, 'nPre', sum(mp), 'pPre', meanF(fW(mp)), 'pVsPre', pp);
                fprintf('   %-5s %-10s %13.0f%% (n=%4d) %13.0f%% (n=%4d) %15.0f%% (n=%4d)\n', names{q + 1}, ...
                        grp{g, 1}, 100 * mean(fW(ms)), sum(ms), 100 * mean(fW(mc)), sum(mc), ...
                        100 * meanF(fW(mp)), sum(mp));
                fprintf('   %-5s %-10s %22s %22s %24s\n', '', '', '', sprintf('p vs control %.2g', pc), ...
                        sprintf('p vs before %.2g', pp));
            end
        end
        fprintf(['   Freezing = the sound stops ongoing movement. More freezing after the sound than\n', ...
                 '   at control times AND than at the same events before means the sound was detected.\n', ...
                 '   Animals are counted per event, so treat p-values as approximate.\n']);
    end

    save(fullfile(opt.OutFolder, 'playbackAnalysis.mat'), 'P');
    fprintf('\nSaved to %s\n', opt.OutFolder);
    if opt.Plot, plotP(P, opt); end
end


% =========================================================================
function s = reclass(s, opt)
    for i = 1:numel(s)
        v = s(i).vectors;
        if isempty(v), continue; end
        v(:, 7) = classifyMoves(v, opt.SwimPx, opt.StillPx, opt.InPlacePx(min(end, s(i).phase + 1)));
        s(i).vectors = v;
        s(i).nSwim = sum(v(:, 7) == 2); s(i).nDrift = sum(v(:, 7) == 1);
        s(i).nStill = sum(v(:, 7) == 0); s(i).nInPlace = sum(v(:, 7) == 3);
    end
end


function r = isRest(c, opt)
% resting = still; with InPlaceIsRest also back-and-forth in place
    r = c == 0 | (opt.InPlaceIsRest & c == 3);
end


function [cls, m3, m1] = classifyMoves(v, swimPx, stillPx, inPlacePx)
% Same classes as groupActivity: 0 still, 1 drifting, 2 swimming, 3 in place.
    m1 = hypot(v(:, 3), v(:, 4)); m3 = hypot(v(:, 5), v(:, 6));
    m3(~isfinite(m3)) = 3 * m1(~isfinite(m3));
    if size(v, 2) >= 8 && ~isempty(inPlacePx)
        pth = v(:, 8);
        % swimming: far in 1 s, or a long fast path that also gets somewhere
        % (a swim with a turn)
        swim = (m1 > swimPx & m3 > 0.5 * swimPx) | ...
               (isfinite(pth) & pth > 3 * swimPx & m3 > swimPx);
        inPlace = ~swim & isfinite(pth) & pth > inPlacePx & m3 < 0.5 * pth & m3 < swimPx;
    else
        swim = m1 > swimPx; inPlace = false(size(m1));
    end
    still = ~swim & ~inPlace & m3 < stillPx;
    cls = zeros(size(m1));
    cls(~swim & ~inPlace & ~still) = 1; cls(swim) = 2; cls(inPlace) = 3;
end


function a = activeAnimals(ev, opt, t0)
% Animals swimming (2) or moving in place (3) right before the event: the
% last sample at <= -3 s (its 3-s window ends at the event, so nothing after
% the event is used). Their expected position at the event is the followed
% position after 3 s. froze = the animal found there at the first sample at
% or after the event is still (no movement in the 3 s after the event).
% Animals not found again are left out.
    if nargin < 3, t0 = 0; end
    a.before = []; a.froze = [];
    rel = ev.rel - t0; s = ev.samples;
    if min(rel) > -6, return; end
    i0 = find(rel <= -3, 1, 'last');
    k1 = find(rel >= 0, 1);
    if isempty(i0) || isempty(k1) || isempty(s(i0).vectors) || isempty(s(k1).vectors), return; end
    v0 = s(i0).vectors; v1 = s(k1).vectors;
    act = find(ismember(v0(:, 7), [2 3]));
    for j = act'
        p = v0(j, 1:2);
        if all(isfinite(v0(j, 5:6))), p = p + v0(j, 5:6); end   % where it was followed to
        d = hypot(v1(:, 1) - p(1), v1(:, 2) - p(2));
        [dm, q] = min(d);
        if isempty(dm) || dm > opt.WakePx, continue; end         % not found again
        a.before(end + 1) = v0(j, 7);
        a.froze(end + 1) = v1(q, 7) == 0;
    end
end


function a = restingAnimals(ev, opt, t0)
% Animals still right before the event: 'still' at a sample means no
% movement during the following 3 s, so the last sample used is at <= -3 s
% (its 3 s end at the event; no information from after the event is used).
% Returns how long each had been still and whether it started swimming
% within RespWin after the event.
    if nargin < 3, t0 = 0; end
    a.restFor = []; a.woke = [];
    rel = ev.rel - t0; s = ev.samples;                     % times relative to the reference time
    if min(rel) > -6, return; end                           % not enough time before t0
    i0 = find(rel <= -3, 1, 'last');
    if isempty(i0) || isempty(s(i0).vectors), return; end
    v0 = s(i0).vectors;
    P0 = v0(isRest(v0(:, 7), opt), 1:2);
    for j = 1:size(P0, 1)
        p0 = P0(j, :);
        % back in time: still at the same spot (bridge short detection gaps)
        tLast = rel(i0); k = i0 - 1;
        while k >= 1
            v = s(k).vectors;
            if ~isempty(v)
                d = hypot(v(:, 1) - p0(1), v(:, 2) - p0(2));
                near = d <= opt.SamePx;
                if any(near & isRest(v(:, 7), opt))
                    tLast = rel(k);
                elseif any(near)
                    break                                   % same spot, but moving
                end
            end
            if rel(i0) - rel(k) > 0 && (tLast - rel(k)) > opt.MaxGap, break; end
            k = k - 1;
        end
        restFor = -tLast;                                   % still from tLast until the event
        % forward: started swimming from that spot after the event?
        woke = false;
        for k = find(rel >= 0, 1):numel(rel)
            if rel(k) >= opt.RespWin, break; end
            v = s(k).vectors;
            if isempty(v), continue; end
            d = hypot(v(:, 1) - p0(1), v(:, 2) - p0(2));
            if any(d <= opt.WakePx & v(:, 7) == 2), woke = true; break; end
        end
        a.restFor(end + 1) = restFor; a.woke(end + 1) = woke;
    end
end


function m = meanRows(X)
    m = nan(size(X, 1), 1);
    for i = 1:size(X, 1)
        x = X(i, isfinite(X(i, :)));
        if ~isempty(x), m(i) = mean(x); end
    end
end


function m = meanF(x)
    x = x(isfinite(x)); if isempty(x), m = NaN; else, m = mean(x); end
end


function p = rankSumP(a, b)
% Two-sided Mann-Whitney, normal approximation with tie-averaged ranks.
    a = a(isfinite(a)); b = b(isfinite(b));
    n1 = numel(a); n2 = numel(b);
    if n1 < 2 || n2 < 2, p = NaN; return; end
    x = [a(:); b(:)]; [xs, o] = sort(x); rk = zeros(size(x)); i = 1;
    while i <= numel(xs)
        j = i; while j < numel(xs) && xs(j + 1) == xs(i), j = j + 1; end
        rk(o(i:j)) = (i + j) / 2; i = j + 1;
    end
    U = sum(rk(1:n1)) - n1 * (n1 + 1) / 2;
    z = (U - n1 * n2 / 2) / sqrt(n1 * n2 * (n1 + n2 + 1) / 12);
    p = erfc(abs(z) / sqrt(2));
end


function p = fisherP(k1, n1, k2, n2)
% Two-sided Fisher exact test for k1/n1 vs k2/n2.
    K = k1 + k2; N = n1 + n2;
    lp = @(k) gammaln(K + 1) - gammaln(k + 1) - gammaln(K - k + 1) + ...
              gammaln(N - K + 1) - gammaln(n1 - k + 1) - gammaln(N - K - n1 + k + 1) - ...
              (gammaln(N + 1) - gammaln(n1 + 1) - gammaln(N - n1 + 1));
    ks = max(0, K - n2):min(K, n1);
    pr = exp(arrayfun(lp, ks));
    p0 = exp(lp(k1));
    p = min(1, sum(pr(pr <= p0 * (1 + 1e-7))));
end


function plotP(P, opt)
    figure('Color', 'w', 'Name', 'Playback responses', 'Position', [80 80 1100 650]);
    names = {'dark', 'light'};
    for q = [0 1]
        subplot(2, 2, q + 1); hold on
        ms = P.isSound & P.phase == q; mc = ~P.isSound & P.phase == q;
        h = [];
        if any(mc), h(end + 1) = bandPlot(P.rel, P.fracSwim(mc, :), opt.PlotBin, [0.5 0.5 0.5]); end
        if any(ms), h(end + 1) = bandPlot(P.rel, P.fracSwim(ms, :), opt.PlotBin, [0.85 0 0]); end
        xline(0, 'k:'); xlabel('Time from event (s)'); ylabel('Fraction of followed animals swimming');
        title(sprintf('Group, %s (%d sounds, %d controls; mean \\pm s.e.m. over events)', ...
                      names{q + 1}, sum(ms), sum(mc)));
        lg = {}; if any(mc), lg{end + 1} = 'control'; end; if any(ms), lg{end + 1} = 'sound'; end
        if ~isempty(h), legend(h, lg); end
    end
    if isempty(P.resting), return; end
    aK = [P.resting.kind]; aP = [P.resting.phase]; aR = [P.resting.restFor]; aW = [P.resting.woke];
    e = opt.RestBins; e(isinf(e)) = max([aR, e(end - 1) + 10]);
    cols = {[0.5 0.5 0.5], [0.85 0 0], [0.2 0.45 0.9]};          % control, sound, before sound
    labs = {'control times', 'after sound', sprintf('same events %g s before', -opt.PreCtrl)};
    for q = [0 1]
        subplot(2, 2, 3 + q); hold on
        ctr = (e(1:end - 1) + e(2:end)) / 2;
        for typ = [0 1 2]
            y = nan(size(ctr));
            for b = 1:numel(ctr)
                m = aP == q & aK == typ & aR >= e(b) & aR < e(b + 1);
                if sum(m) >= 3, y(b) = mean(aW(m)); end
            end
            plot(ctr, y, 'o-', 'Color', cols{typ + 1}, 'LineWidth', 1.5);
        end
        xlabel('Resting for (s) before the event'); ylabel('P(started swimming)');
        title(['Resting animals, ' names{q + 1}]); legend(labs);
    end
end


function h = bandPlot(rel, F, binW, col)
% mean +- s.e.m. over events, after averaging each event within bins of
% binW s (plot only; statistics use the unbinned samples)
    if binW > 0
        e = floor(min(rel) / binW) * binW:binW:max(rel) + binW;
        c = e(1:end - 1) + binW / 2; B = nan(size(F, 1), numel(c));
        for b = 1:numel(c)
            m = rel >= e(b) & rel < e(b + 1);
            if any(m), B(:, b) = meanRows(F(:, m)); end
        end
    else
        c = rel; B = F;
    end
    mu = nan(1, numel(c)); se = mu;
    for b = 1:numel(c)
        x = B(isfinite(B(:, b)), b);
        if ~isempty(x), mu(b) = mean(x); se(b) = std(x) / sqrt(numel(x)); end
    end
    ok = isfinite(mu) & isfinite(se);
    xs = c(ok); lo = mu(ok) - se(ok); hi = mu(ok) + se(ok);
    if numel(xs) > 1
        fill([xs, fliplr(xs)], [lo, fliplr(hi)], col, 'FaceAlpha', 0.2, 'EdgeColor', 'none');
    end
    h = plot(c, mu, 'Color', col, 'LineWidth', 1.5);
end


function m = meanCols(X)
    m = nan(1, size(X, 2));
    for j = 1:size(X, 2)
        x = X(isfinite(X(:, j)), j);
        if ~isempty(x), m(j) = mean(x); end
    end
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end
