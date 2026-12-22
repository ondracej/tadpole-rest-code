function R = speakerWall(src, varargin)
%SPEAKERWALL  Does the position of the speaker in the jar change where the
%animals are? For every session (drift.mat of runSessions) the speaker is
%outlined by hand, video by video (it drifts), and the drift samples are
%related to it: time at the wall / in open water, near the speaker, near
%its cable, still - per video and phase, against the speaker's distance
%from the wall.
%
%   R = speakerWall('G:\Tadpoles\3Tadpoles_perturbation\3T_sessions.xlsx')
%   R = speakerWall({'G:\...\Results\20190803_11-35\drift.mat', ...}, 'Changes', {'2019-08-07 09:45:55'})
%
%   Outlining (on the FIRST and the LAST frame of every video, so movement
%   during a video is caught; 'Frames', 'middle' = one middle frame per
%   video instead; saved as speaker_outline.mat next to the drift.mat and
%   reused):
%     1. click around the speaker body (4-12 points along its edge, in
%        order), Enter to finish
%     2. click along the cable from the speaker to the rim, Enter to finish
%     Enter alone (no clicks) = keep the outline shown in yellow (the
%     previous video's); key N = no speaker in the water in this video;
%     key S = cannot tell (frame too dark/bright): no outline, the speaker
%     measures of that period are left out (wall measures are kept).
%   'Changes' adds outlining points inside a video, at clock times (e.g.
%   the moment the speaker was taken out, or moved by hand): a new outline
%   (or N) is asked for the frame just after that time.
%
%   Per sample (every 30 s), with the wall fitted from the animals'
%   positions in that session:
%     near wall       within 'WallMm' of the wall (default 5)
%     open water      farther than that
%     near speaker    'GapMm'-'ZoneMm' from the speaker's outline (default
%                     3-12 mm; animals touching it are hidden by the
%                     detection's dark-object mask), with the share expected
%                     if animals were spread evenly over the free water
%     near cable      within 'CableMm' of the cable (default 5)
%     still           movement class still
%   Rows: session x speaker period (video or 'Changes' piece) x phase, with
%   at least 'MinMin' minutes (default 10). Plot: open-water % against the
%   speaker's distance from the wall, light and dark; periods without a
%   speaker at the left. Rows are not independent (same animals, adjacent
%   hours), so the result is descriptive: no p-values.
%
%   Automatic ('Auto', true, default): only the first frame of a session (and
%   every 'Changes' frame) is outlined by hand. Every other frame is matched
%   to the hand outlines by cross-correlating the speaker's surroundings
%   (gradient images, so light and infrared frames both work) within
%   'SearchPx' (default 40) px; the outline is moved by the shift found.
%   A match below 'MinCorr' (default 0.6) asks for a hand outline, which
%   then serves as a further reference (e.g. the first dark frame). After a
%   'no speaker' answer, poor matches stay 'no speaker'. A figure (and
%   speaker_outlines.png) shows all outlines of a session for checking.
%   Clicks are drawn at once (cyan); Backspace undoes the last one. The
%   image is shown inverted ('Invert', true) so the dark speaker is bright.
%   'Phantom' folder of a session WITH the earphone (its speaker_outline.mat
%   and drift.mat): in sessions without an earphone the same outline is
%   placed at the same place relative to the wall, as a control for the
%   place itself (rows 'phantom').
%   'Exclude' n x 2 cell of clock times {'2019-08-02 14:54', '2019-08-02 15:17'; ...}:
%   samples in these periods are left out (lighting changes, handling).
%   Scale: 'JarMm' (any value, e.g. JAR_MM) = px/mm per session from its
%   jar_outer.mat via sessionPxPerMm; otherwise 'PxPerMm' for all sessions.
%   Options: 'PxPerMm' (default 4.97), 'StartTime' (cell, one per session,
%   if drift.mat lacks it), 'Redo' false (outline again), 'Out' xlsx
%   (default speaker_wall.xlsx next to the first session), 'Plot' true.
    p = inputParser;
    p.addParameter('PxPerMm', 4.97);
    p.addParameter('JarMm', []);
    p.addParameter('WallMm', 5);
    p.addParameter('GapMm', 3);
    p.addParameter('ZoneMm', 12);
    p.addParameter('CableMm', 5);
    p.addParameter('MinMin', 10);
    p.addParameter('MinSamples', 200);
    p.addParameter('Changes', {});
    p.addParameter('Frames', 'ends');
    p.addParameter('Invert', true);
    p.addParameter('Auto', true);
    p.addParameter('MinCorr', 0.6);
    p.addParameter('SearchPx', 40);
    p.addParameter('StartTime', {});
    p.addParameter('Redo', false);
    p.addParameter('Exclude', {});
    p.addParameter('Phantom', '');
    p.addParameter('Out', '');
    p.addParameter('Plot', true);
    p.parse(varargin{:}); opt = p.Results;
    pxmm = opt.PxPerMm;
    files = sessionFiles(src);
    if isempty(files), error('speakerWall:none', 'No drift.mat found.'); end
    changes = opt.Changes; if ischar(changes), changes = {changes}; end
    chT = cellfun(@datenum, changes);
    rows = {};
    ph0 = [];
    if ~isempty(opt.Phantom)                                     % reference outline for sessions without earphone
        O = load(fullfile(opt.Phantom, 'speaker_outline.mat'));
        j = find(~[O.seg.none] & ~cellfun(@isempty, {O.seg.poly}), 1);
        if isempty(j), error('speakerWall:phantom', 'No earphone outline in %s.', opt.Phantom); end
        Lr = load(fullfile(opt.Phantom, 'drift.mat')); Pr = zeros(0, 2);
        for k = 1:numel(Lr.D.samples), v = Lr.D.samples(k).vectors; if ~isempty(v), Pr = [Pr; v(:, 1:2)]; end, end %#ok<AGROW>
        [rcx, rcy, rR] = fitWall(Pr(:, 1), Pr(:, 2));
        ph0 = struct('poly', O.seg(j).poly, 'cable', O.seg(j).cable, 'c', [rcx rcy], 'R', rR);
        fprintf('Phantom earphone: outline of %s (first outlined period), placed relative to each session''s wall\n', opt.Phantom);
    end
    for f = 1:numel(files)
        L = load(files{f}); D = L.D; S = D.samples;
        [folder, ~] = fileparts(files{f}); [~, sess] = fileparts(folder);
        if numel(S) < opt.MinSamples
            fprintf('\n== %s: only %d samples, skipped (''MinSamples'' %d)\n', sess, numel(S), opt.MinSamples); continue
        end
        t0 = startOf(D, opt.StartTime, f);
        if ~isempty(opt.Exclude) && isfinite(t0)                 % periods left out (e.g. lighting changes)
            ex = opt.Exclude; if size(ex, 2) ~= 2, ex = reshape(ex, 2, []).'; end
            ts = ([S.t]' / 86400) + t0; drop = false(size(ts));
            for e = 1:size(ex, 1)
                drop = drop | (ts >= datenum(ex{e, 1}) & ts < datenum(ex{e, 2}));
            end
            if any(drop)
                fprintf('  %d samples (%.0f min) left out (''Exclude'')\n', sum(drop), sum(drop) * 0.5);
                S = S(~drop);
            end
        end
        t = [S.t]'; ph = [S.phase]'; vid = [S.video]'; fr = [S.frame]';
        fprintf('\n== %s: %d samples, %.1f h, %d videos\n', sess, numel(S), (t(end) - t(1)) / 3600, numel(D.videos));
        if ~isempty(opt.JarMm)                                   % scale of this session (bottom plane) from its jar rim
            pxmm = sessionPxPerMm(folder);
        end
        % ---- speaker outlines -----------------------------------------------------------
        oFile = fullfile(folder, 'speaker_outline.mat');
        if exist(oFile, 'file') && ~opt.Redo
            O = load(oFile); seg = O.seg; fprintf('  outlines from %s (%d periods)\n', oFile, numel(seg));
        else
            seg = periods(t, vid, t0, chT, opt.Frames);
            refs = struct('img', {}, 'poly', {}, 'cable', {});    % hand outlines of this session
            prev = []; nHand = 0;
            for k = 1:numel(seg)
                i = seg(k).sample;
                img = readFrameSafe(D.videos{vid(i)}, fr(i));
                ttl = sprintf('%s  video %d  %s  (%s)', sess, vid(i), clockStr(t0, t(i)), seg(k).where);
                seg(k).corr = NaN; seg(k).shift = [NaN NaN]; seg(k).auto = false;
                isChange = strcmp(seg(k).where, 'just after the change');
                if opt.Auto && isempty(refs) && ~isChange && k > 1 && seg(k - 1).none
                    seg(k).poly = zeros(0, 2); seg(k).cable = zeros(0, 2); seg(k).none = true; seg(k).auto = true;
                    fprintf('  video %3d %-12s auto: no earphone (as before; add a ''Changes'' time where it went in)\n', vid(i), seg(k).where);
                    continue
                end
                if opt.Auto && ~isempty(refs) && ~isChange
                    [best, sh, rr] = bestMatch(refs, img, opt.SearchPx);
                    if best >= opt.MinCorr
                        seg(k).poly = refs(rr).poly + sh; seg(k).cable = refs(rr).cable + sh;
                        seg(k).none = false; seg(k).auto = true; seg(k).corr = best; seg(k).shift = sh;
                        fprintf('  video %3d %-12s auto: shift (%+.1f, %+.1f) px, r = %.2f\n', vid(i), seg(k).where, sh, best);
                        prev = seg(k); continue
                    elseif k > 1 && seg(k - 1).none
                        seg(k).poly = zeros(0, 2); seg(k).cable = zeros(0, 2); seg(k).none = true; seg(k).auto = true;
                        seg(k).corr = best;
                        fprintf('  video %3d %-12s auto: still no speaker (best match r = %.2f)\n', vid(i), seg(k).where, best);
                        continue
                    end
                    fprintf('  video %3d %-12s match too poor (r = %.2f): outline by hand\n', vid(i), seg(k).where, best);
                    if ~isempty(prev) && ~prev.none, prev.poly = refs(rr).poly + sh; prev.cable = refs(rr).cable + sh; end
                end
                [seg(k).poly, seg(k).cable, seg(k).none] = outline(img, ttl, prev, opt.Invert);
                nHand = nHand + 1;
                if ~seg(k).none && isempty(seg(k).poly)
                    fprintf('  video %3d %-12s skipped (cannot tell): speaker measures left out\n', vid(i), seg(k).where);
                    continue
                end
                if ~seg(k).none
                    prev = seg(k);
                    refs(end + 1) = struct('img', img, 'poly', seg(k).poly, 'cable', seg(k).cable); %#ok<AGROW>
                else
                    prev = seg(k);
                end
            end
            nAuto = sum([seg.auto]);
            fprintf('  %d outlines by hand, %d found automatically\n', nHand, nAuto);
            save(oFile, 'seg'); fprintf('  saved %s\n', oFile);
            if opt.Plot, showOutlines(D, seg, vid, fr, sess, folder); end
        end
        % ---- wall and positions ------------------------------------------------------------
        P = zeros(0, 4);
        for k = 1:numel(S)
            v = S(k).vectors; if isempty(v), continue; end
            P = [P; v(:, 1:2), v(:, 7), repmat(k, size(v, 1), 1)]; %#ok<AGROW>
        end
        [cx, cy, Rw] = fitWall(P(:, 1), P(:, 2));
        fprintf('  wall: centre (%.0f, %.0f), radius %.0f px = %.1f mm\n', cx, cy, Rw, Rw / pxmm);
        dW = (Rw - hypot(P(:, 1) - cx, P(:, 2) - cy)) / pxmm;
        isPh = false(numel(seg), 1);
        if ~isempty(ph0) && all([seg.none])                     % session without earphone: phantom at its later place
            sc = Rw / ph0.R;
            for k = 1:numel(seg)
                seg(k).poly = [cx cy] + (ph0.poly - ph0.c) * sc; seg(k).none = false; isPh(k) = true;
                if size(ph0.cable, 1) >= 2, seg(k).cable = [cx cy] + (ph0.cable - ph0.c) * sc; else, seg(k).cable = zeros(0, 2); end
            end
            fprintf('  no earphone in this session: phantom outline placed at the later earphone position\n');
        end
        segOf = arrayfun(@(k) find([seg.t] <= t(k), 1, 'last'), (1:numel(S))');
        segP = segOf(P(:, 4));
        % per period: distances to speaker and cable, expected shares
        dSp = nan(size(P, 1), 1); dCa = dSp; zRot = dSp;
        info = repmat(struct('fromWall', NaN, 'reach', NaN, 'areaMm2', NaN, 'zoneChance', NaN, 'cableChance', NaN, 'angle', NaN), numel(seg), 1);
        rP = hypot(P(:, 1) - cx, P(:, 2) - cy); aP = atan2(P(:, 2) - cy, P(:, 1) - cx);
        [gx, gy] = meshgrid(cx - Rw:2:cx + Rw, cy - Rw:2:cy + Rw);
        inJar = hypot(gx - cx, gy - cy) <= Rw; gx = gx(inJar); gy = gy(inJar);
        for k = 1:numel(seg)
            if seg(k).none || isempty(seg(k).poly), continue; end
            m = segP == k;
            dSp(m) = distPoly(P(m, 1:2), seg(k).poly) / pxmm;
            % chance that keeps each animal's distance from the wall: the same
            % positions turned around the jar centre in 10-deg steps; per position
            % the share of turns that land in the zone (turns onto the speaker
            % itself, where an animal could not be seen, are left out)
            hit = zeros(sum(m), 1); ok = hit;
            for th = (10:10:350) * pi / 180
                X = [cx + rP(m) .* cos(aP(m) + th), cy + rP(m) .* sin(aP(m) + th)];
                dd = distPoly(X, seg(k).poly) / pxmm; vis = dd >= opt.GapMm;
                hit = hit + (vis & dd <= opt.ZoneMm); ok = ok + vis;
            end
            zRot(m) = hit ./ max(ok, 1);
            if size(seg(k).cable, 1) >= 2, dCa(m) = distLine(P(m, 1:2), seg(k).cable) / pxmm; end
            gS = distPoly([gx gy], seg(k).poly) / pxmm; free = gS >= opt.GapMm;
            info(k).zoneChance = 100 * mean(gS(free) <= opt.ZoneMm);
            if size(seg(k).cable, 1) >= 2
                gC = distLine([gx gy], seg(k).cable) / pxmm; info(k).cableChance = 100 * mean(gC(free) <= opt.CableMm);
            end
            rv = hypot(seg(k).poly(:, 1) - cx, seg(k).poly(:, 2) - cy);
            info(k).fromWall = (Rw - max(rv)) / pxmm; info(k).reach = (Rw - min(rv)) / pxmm;
            info(k).areaMm2 = polyarea(seg(k).poly(:, 1), seg(k).poly(:, 2)) / pxmm ^ 2;
            c = mean(seg(k).poly, 1); info(k).angle = mod(atan2d(c(2) - cy, c(1) - cx), 360);
        end
        nearW = dW <= opt.WallMm; still = P(:, 3) == 0;
        zone = dSp >= opt.GapMm & dSp <= opt.ZoneMm; cab = dCa <= opt.CableMm;
        % ---- rows: period x phase --------------------------------------------------------------
        for k = 1:numel(seg)
            for q = [1 0]
                sm = find(segOf == k & ph == q);
                if numel(sm) * 0.5 < opt.MinMin, continue; end       % samples every 30 s
                m = ismember(P(:, 4), sm);
                if ~any(m), continue; end
                n = accumarray(P(m, 4), 1, [numel(S) 1]); n = n(sm);
                pct = @(x) 100 * mean(x(m));
                ztxt = NaN; ctxt = NaN; zs = NaN; zr = NaN;
                if ~seg(k).none && ~isempty(seg(k).poly)
                    ztxt = pct(zone); zr = 100 * mean(zRot(m), 'omitnan'); zs = 100 * mean(zone(m & still)) ; if ~any(m & still), zs = NaN; end
                    if isfinite(info(k).cableChance), ctxt = pct(cab); end
                end
                lbl = 'light'; if q == 0, lbl = 'dark'; end
                spk = 'yes'; if seg(k).none, spk = 'none'; elseif isempty(seg(k).poly), spk = 'unknown'; elseif isPh(k), spk = 'phantom'; end
                rows(end + 1, :) = {sess, seg(k).video, clockStr(t0, t(sm(1))), clockStr(t0, t(sm(end))), lbl, ...
                    round(numel(sm) * 0.5 / 60, 2), spk, round(info(k).fromWall, 1), round(info(k).reach, 1), round(info(k).areaMm2), round(info(k).angle), ...
                    round(mean(n), 2), round(pct(nearW), 1), round(100 - pct(nearW), 1), round(pct(still), 1), ...
                    round(ztxt, 2), round(zr, 2), round(info(k).zoneChance, 1), round(zs, 2), round(ctxt, 2), round(info(k).cableChance, 1)}; %#ok<AGROW>
            end
        end
    end
    vn = {'session', 'video', 'from', 'to', 'phase', 'hours', 'speaker', 'speakerFromWallMm', 'speakerReachMm', 'speakerAreaMm2', ...
          'speakerAngleDeg', 'animalsPerSample', 'nearWallPct', 'openWaterPct', 'stillPct', 'nearSpeakerPct', ...
          'nearSpeakerRotatedPct', 'nearSpeakerChancePct', 'stillNearSpeakerPct', 'nearCablePct', 'nearCableChancePct'};
    if isempty(rows), rows = cell(0, numel(vn)); end
    R = cell2table(rows, 'VariableNames', vn);
    fprintf('\n'); disp(R)
    summarise(R, opt);
    out = opt.Out;
    if isempty(out), out = fullfile(fileparts(fileparts(files{1})), 'speaker_wall.xlsx'); end
    try, writetable(R, out); fprintf('Saved %s\n', out); catch err, fprintf('Could not save %s: %s\n', out, err.message); end
    if opt.Plot, plotIt(R); end
end


% =========================================================================
function files = sessionFiles(src)
    if iscell(src), files = src(:)'; return; end
    src = char(src);
    if endsWith(lower(src), '.mat'), files = {src}; return; end
    T = readtable(src, 'TextType', 'char');
    files = {};
    for s = 1:height(T)
        if isempty(T.outFolder{s}), continue; end
        f = fullfile(T.outFolder{s}, 'drift.mat');
        if exist(f, 'file'), files{end + 1} = f; %#ok<AGROW>
        else, fprintf('  %s: no drift.mat (not run yet?), skipped\n', T.name{s}); end
    end
end


function t0 = startOf(D, given, f)
    t0 = NaN;
    if ~isempty(given) && numel(given) >= f && ~isempty(given{f}), t0 = datenum(given{f}); return; end
    if isfield(D, 'options') && isfield(D.options, 'StartTime') && ~isempty(D.options.StartTime)
        v = D.options.StartTime; if ischar(v) || isstring(v), v = datenum(char(v)); end
        t0 = v;
    end
end


function s = clockStr(t0, ts)
    if isfinite(t0), s = datestr(t0 + ts / 86400, 'dd mmm HH:MM'); else, s = sprintf('%.2f h', ts / 3600); end
end


function seg = periods(t, vid, t0, chT, how)
% outlining points: per video its first and last frame ('ends', default) or
% its middle frame ('middle'), plus one after every change time. Each
% outline holds from its own time to the next one; with 'ends' the last
% frame's outline holds for the second half of the video.
    seg = struct('t', {}, 'video', {}, 'sample', {}, 'where', {}, 'poly', {}, 'cable', {}, 'none', {});
    starts = zeros(0, 3); where = {};
    for v = unique(vid(:))'
        i = find(vid == v);
        if strcmpi(how, 'middle')
            starts(end + 1, :) = [t(i(1)), v, i(round(end / 2))]; where{end + 1} = 'middle frame'; %#ok<AGROW>
        else
            starts(end + 1, :) = [t(i(1)), v, i(1)]; where{end + 1} = 'first frame'; %#ok<AGROW>
            if numel(i) > 1
                starts(end + 1, :) = [(t(i(1)) + t(i(end))) / 2, v, i(end)]; where{end + 1} = 'last frame'; %#ok<AGROW>
            end
        end
    end
    if isfinite(t0)
        for c = chT(:)'
            tc = (c - t0) * 86400;
            j = find(t >= tc, 1);
            if isempty(j) || tc < t(1), continue; end
            starts(end + 1, :) = [tc, vid(j), j]; where{end + 1} = 'just after the change'; %#ok<AGROW>
        end
    end
    [starts, o] = sortrows(starts, 1); where = where(o);
    for k = 1:size(starts, 1)
        seg(k).t = starts(k, 1); seg(k).video = starts(k, 2); seg(k).sample = starts(k, 3); seg(k).where = where{k};
        seg(k).poly = zeros(0, 2); seg(k).cable = zeros(0, 2); seg(k).none = false;
    end
end


function [poly, cable, none] = outline(img, ttl, prev, invert)
% clicks are shown as they are placed (cyan points and line); the image is
% shown inverted by default, so the dark speaker is bright and the black
% cursor stays visible on it
    if nargin < 4, invert = true; end
    im = double(img(:, :, 1)); im = (im - min(im(:))) / max(eps, max(im(:)) - min(im(:)));
    im = adapthisteq(imadjust(im, stretchlim(im, [0.01 0.99])));    % local contrast: dark/overexposed frames
    if invert, im = 1 - im; end
    fh = figure('Color', 'w', 'Name', 'Outline the speaker');
    imshow(im, []); hold on;
    hasPrev = ~isempty(prev) && ~prev.none && size(prev.poly, 1) >= 2;
    if hasPrev
        plot(prev.poly([1:end 1], 1), prev.poly([1:end 1], 2), 'y-', 'LineWidth', 1);
        if size(prev.cable, 1) >= 2, plot(prev.cable(:, 1), prev.cable(:, 2), 'y--', 'LineWidth', 1); end
    end
    poly = zeros(0, 2); cable = zeros(0, 2);
    [poly, key] = clickPoints({ttl, 'SPEAKER: click around its edge (4-12 points), Enter to finish', ...
                               'Enter alone = same as yellow; N = no speaker; S = cannot tell (skip); Backspace = undo'}, true);
    none = any(key == 'n' | key == 'N');
    if none, close(fh); return; end
    if any(key == 's' | key == 'S')                          % cannot tell: no outline, speaker measures left out
        poly = zeros(0, 2); cable = zeros(0, 2); close(fh); return
    end
    if isempty(poly)                                         % Enter alone: same as before
        if hasPrev, poly = prev.poly; cable = prev.cable; else, none = true; end
        close(fh); return
    end
    cable = clickPoints({ttl, 'CABLE: click along it from the speaker to the rim, Enter to finish', ...
                         'Enter alone = same as yellow (or no cable); Backspace = undo'}, false);
    if isempty(cable) && hasPrev, cable = prev.cable; end
    close(fh);
end


function [pts, key] = clickPoints(ttl, closed)
% one click at a time; ONE line shows exactly what will be stored (for the
% speaker closed back to the first point). Enter ends, Backspace undoes,
% any other key is returned in key. A speaker outline that crosses itself
% is refused and clicked again.
    key = [];
    while true
        title(ttl, 'Interpreter', 'none');
        pts = zeros(0, 2);
        hL = plot(NaN, NaN, 'c-o', 'MarkerFaceColor', 'c', 'MarkerSize', 5, 'LineWidth', 1.3);
        while true
            [x, y, b] = ginput(1);
            if isempty(x), break; end                        % Enter
            if b == 8                                        % Backspace
                if ~isempty(pts), pts(end, :) = []; end
            elseif b ~= 1
                key = b; break
            else
                xl = xlim; yl = ylim;                        % clicks outside the image are ignored
                if x < xl(1) || x > xl(2) || y < yl(1) || y > yl(2), continue; end
                pts(end + 1, :) = [x, y]; %#ok<AGROW>
            end
            show = pts; if closed && size(pts, 1) >= 3, show = pts([1:end 1], :); end
            if isempty(show), show = [NaN NaN]; end
            set(hL, 'XData', show(:, 1), 'YData', show(:, 2)); drawnow;
        end
        if ~isempty(key) || ~closed || size(pts, 1) < 3 || ~selfCrossing(pts), return; end
        delete(hL);
        ttl = [ttl(1), {'The outline crossed itself: click around the edge again, in order'}];
    end
end


function [best, sh, rr] = bestMatch(refs, img, win)
% best match of any hand-outlined reference (light or dark frames) in this frame
    best = -Inf; sh = [0 0]; rr = 1;
    for r = 1:numel(refs)
        [c, d] = matchSpeaker(refs(r).img, refs(r).poly, refs(r).cable, img, win);
        if c > best, best = c; sh = d; rr = r; end
    end
end


function [c, d] = matchSpeaker(refImg, poly, cable, img, win)
% shift of the speaker between a reference frame and this frame: normalised
% cross-correlation of the gradient images (edges look alike in light and
% infrared) of the speaker's surroundings, searched within +-win px
    g = @(I) imgradient(imgaussfilt(double(I(:, :, 1)), 1.5));
    A = g(refImg); B = g(img);
    [H, W] = size(A);
    pts = poly; if size(cable, 1) >= 1, pts = [pts; cable(1:min(end, 3), :)]; end
    x1 = max(1, floor(min(pts(:, 1))) - 10); x2 = min(W, ceil(max(pts(:, 1))) + 10);
    y1 = max(1, floor(min(pts(:, 2))) - 10); y2 = min(H, ceil(max(pts(:, 2))) + 10);
    T = A(y1:y2, x1:x2);
    sx1 = max(1, x1 - win); sx2 = min(size(B, 2), x2 + win);
    sy1 = max(1, y1 - win); sy2 = min(size(B, 1), y2 + win);
    Sr = B(sy1:sy2, sx1:sx2);
    if any(size(Sr) < size(T)) || std(T(:)) == 0, c = -Inf; d = [0 0]; return; end
    C = normxcorr2(T, Sr);
    [h, w] = size(T); C = C(h:end - h + 1, w:end - w + 1);        % template fully inside
    if isempty(C), c = -Inf; d = [0 0]; return; end
    [c, ix] = max(C(:)); [r, q] = ind2sub(size(C), ix);
    d = [sx1 + q - 1 - x1, sy1 + r - 1 - y1];
end


function showOutlines(D, seg, vid, fr, sess, folder)
% all outlines of the session on its last frame: blue (early) to red (late);
% dashed = found automatically
    i = seg(end).sample; img = readFrameSafe(D.videos{vid(i)}, fr(i));
    fh = figure('Color', 'w', 'Name', ['Speaker outlines ' sess]); imshow(img, []); hold on;
    cm = jet(max(2, numel(seg)));
    for k = 1:numel(seg)
        if seg(k).none || isempty(seg(k).poly), continue; end
        ls = '-'; if isfield(seg, 'auto') && seg(k).auto, ls = '--'; end
        plot(seg(k).poly([1:end 1], 1), seg(k).poly([1:end 1], 2), ls, 'Color', cm(k, :), 'LineWidth', 1);
        if size(seg(k).cable, 1) >= 2, plot(seg(k).cable(:, 1), seg(k).cable(:, 2), ls, 'Color', cm(k, :)); end
    end
    title({[sess ': speaker outlines, blue = early, red = late'], 'solid = by hand, dashed = found automatically'}, 'Interpreter', 'none');
    try, exportgraphics(fh, fullfile(folder, 'speaker_outlines.png')); catch, end
end


function tf = selfCrossing(P)
% true if any two non-adjacent edges of the closed polygon cross
    n = size(P, 1); tf = false; Q = P([1:end 1], :);
    cr = @(a, b, c) (b(1) - a(1)) * (c(2) - a(2)) - (b(2) - a(2)) * (c(1) - a(1));
    for i = 1:n
        for j = i + 2:n
            if i == 1 && j == n, continue; end                % these two share a corner
            a = Q(i, :); b = Q(i + 1, :); c = Q(j, :); d = Q(j + 1, :);
            if cr(a, b, c) * cr(a, b, d) < 0 && cr(c, d, a) * cr(c, d, b) < 0, tf = true; return; end
        end
    end
end


function d = distPoly(X, poly)
% distance to the outline; 0 inside
    d = distLine(X, poly([1:end 1], :));
    d(inpolygon(X(:, 1), X(:, 2), poly(:, 1), poly(:, 2))) = 0;
end


function d = distLine(X, L)
% distance of points to a polyline
    d = inf(size(X, 1), 1);
    for i = 1:size(L, 1) - 1
        a = L(i, :); v = L(i + 1, :) - a; l2 = max(sum(v .^ 2), eps);
        s = min(1, max(0, ((X(:, 1) - a(1)) * v(1) + (X(:, 2) - a(2)) * v(2)) / l2));
        d = min(d, hypot(X(:, 1) - a(1) - s * v(1), X(:, 2) - a(2) - s * v(2)));
    end
end


function [cx, cy, R] = fitWall(x, y)
% outer edge of the dense ring of positions (as in sleapWall / novelObjectDrift)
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


function summarise(R, opt)
% per session and phase, hours-weighted; then light vs dark over all sessions
    if isempty(R), return; end
    fprintf('SUMMARY per session (hours-weighted; descriptive, rows are not independent)\n');
    fprintf('  %-16s %-6s %6s %8s %8s %8s %10s %10s %8s\n', 'session', 'phase', 'hours', 'reach', 'open w.', 'still', 'near spk', 'rotated', 'ratio');
    ss = unique(R.session, 'stable');
    tot = struct('light', [0 0 0], 'dark', [0 0 0]);
    for i = 1:numel(ss)
        for ph = {'light', 'dark'}
            m = strcmp(R.session, ss{i}) & strcmp(R.phase, ph{1}) & ismember(R.speaker, {'yes', 'phantom'});
            if ~any(m), continue; end
            isP = all(strcmp(R.speaker(m), 'phantom'));
            w = R.hours(m); wm = @(x) sum(w .* x, 'omitnan') / sum(w(isfinite(x)));
            o = wm(R.nearSpeakerPct(m)); c = wm(R.nearSpeakerRotatedPct(m));
            tag = ''; if isP, tag = ' (phantom)'; end
            fprintf('  %-16s %-6s %6.1f %6.1f mm %7.1f%% %7.1f%% %9.2f%% %9.2f%% %8.2f%s\n', ss{i}, ph{1}, sum(w), ...
                    wm(R.speakerReachMm(m)), wm(R.openWaterPct(m)), wm(R.stillPct(m)), o, c, o / c, tag);
            if isP, key = ['p' ph{1}]; else, key = ph{1}; end
            if ~isfield(tot, key), tot.(key) = [0 0 0]; end
            tot.(key) = tot.(key) + [sum(w), sum(w) * o, sum(w) * c];
        end
    end
    for ph = {'light', 'dark', 'plight', 'pdark'}
        if ~isfield(tot, ph{1}), continue; end
        t = tot.(ph{1}); if t(1) == 0, continue; end
        lb = ph{1}; if lb(1) == 'p', lb = [lb(2:end) ', NO earphone (phantom at its later place)']; end
        fprintf('  ALL %-6s %6.1f h: near the earphone place %.2f%% vs %.2f%% expected (ratio %.2f)  [%s]\n', ...
                '', t(1), t(2) / t(1), t(3) / t(1), t(2) / t(3), lb);
    end
    m = strcmp(R.speaker, 'none');
    if any(m), fprintf('  no speaker: %.1f h, open water %.1f%%\n', sum(R.hours(m)), sum(R.hours(m) .* R.openWaterPct(m)) / sum(R.hours(m))); end
    fprintf(['  reach = how far the speaker reaches into the jar from the wall; near spk = animals %g-%g mm from its outline;\n', ...
             '  rotated = the same, expected if each animal kept its distance from the wall but sat at a random angle.\n'], opt.GapMm, opt.ZoneMm);
end


function plotIt(R)
    if isempty(R), return; end
    figure('Color', 'w', 'Name', 'Speaker position and open water', 'Position', [100 100 900 380]);
    for s = 1:2
        subplot(1, 2, s); hold on;
        if s == 1
            y = R.openWaterPct; yl = 'animals in open water (%)';
        else
            y = 100 * R.nearSpeakerPct ./ R.nearSpeakerRotatedPct; yl = 'near speaker (% of expected, rotation null)';
        end
        x = R.speakerReachMm; none = strcmp(R.speaker, 'none');
        xn = min([x; 0]) - 4;
        for ph = {'light', 'dark'}
            m = strcmp(R.phase, ph{1}); c = [0.9 0.6 0.1]; if strcmp(ph{1}, 'dark'), c = [0.2 0.3 0.7]; end
            sz = 15 + 60 * R.hours / max(R.hours);
            scatter(x(m & ~none), y(m & ~none), sz(m & ~none), c, 'filled', 'MarkerFaceAlpha', 0.7);
            if s == 1, scatter(xn * ones(sum(m & none), 1), y(m & none), sz(m & none), c, 'LineWidth', 1.5); end
        end
        xlabel('speaker: how far it reaches into the jar from the wall (mm)'); ylabel(yl);
        if s == 2, yline(100, ':'); end
        if s == 1 && any(none), text(xn, max(y) * 1.05, 'no speaker', 'HorizontalAlignment', 'center', 'FontSize', 8); end
        box off; grid on;
    end
    legend({'light', 'dark'}, 'Location', 'best'); legend boxoff;
end
