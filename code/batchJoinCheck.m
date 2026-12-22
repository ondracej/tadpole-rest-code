function R = batchJoinCheck(sheets, checkRoot, varargin)
%BATCHJOINCHECK  Check all 10-fps (duplicate-frame) sessions of one or more
%sessions sheets for joins, without writing new videos.
%
%   R = batchJoinCheck('G:\Tadpoles\6Tadpoles_Grp1\6Tadpoles_Grp1_sessions_template.xlsx', 'G:\Tadpoles\check')
%   R = batchJoinCheck({sheet61, sheet104, sheet101, sheet3T}, 'G:\Tadpoles\check')
%
%   For every session whose videos run at a nominal >= 5 frames/s, dedupAvi
%   is run with 'Write', false (log in <checkRoot>\<session>). Per session:
%     - share of new images per video: ~20% = real 2 images/s (OK);
%       anything else is flagged (missing or extra copies)
%     - the largest changes between consecutive images (> 'Factor' x the
%       median change of new images), with the median brightness just
%       before and after:
%         brightness changes strongly -> light switch (or a join across one)
%         brightness unchanged        -> JOIN or a disturbance (hand,
%                                        earphone, camera knock): look at it
%   Sessions already checked are skipped (option 'Redo', true).
%   Summary: printed, and saved as <checkRoot>\join_check.xlsx (sheets
%   'sessions' and 'changes'). Open each 'look' line in the video.
%
%   Options: 'Redo' false, 'Factor' 10 (x median change), 'MaxList' 12
%   (largest changes listed per session), 'Only' {session names}
    p = inputParser;
    p.addParameter('Redo', false);
    p.addParameter('Factor', 10);
    p.addParameter('MaxList', 12);
    p.addParameter('Only', {});
    p.parse(varargin{:}); opt = p.Results;
    if ~iscell(sheets), sheets = {sheets}; end
    if ~exist(checkRoot, 'dir'), mkdir(checkRoot); end
    sessRows = {}; chRows = {};
    for q = 1:numel(sheets)
        T = readtable(sheets{q}, 'TextType', 'char');
        for s = 1:height(T)
            name = T.name{s};
            if isempty(name) || (~isempty(opt.Only) && ~any(strcmp(opt.Only, name))), continue; end
            V = aviDir(T.videos{s});
            if isempty(V), fprintf('%-28s no videos found\n', name); continue; end
            f1 = fullfile(V(1).folder, V(1).name);
            [~, fpsH] = aviInfo(f1);
            if ~isfinite(fpsH), try, r = VideoReader(f1); fpsH = r.FrameRate; catch, fpsH = NaN; end, end
            if fpsH < 5
                fprintf('%-28s %d videos at %.1f frames/s: no duplicate frames expected, skipped\n', name, numel(V), fpsH);
                sessRows(end + 1, :) = {name, numel(V), fpsH, NaN, NaN, NaN, 'skipped (not 10 fps)'}; %#ok<AGROW>
                continue
            end
            out = fullfile(checkRoot, name); logF = fullfile(out, 'dedup_log.mat');
            fprintf('\n===== %s (%d videos, %.1f frames/s) =====\n', name, numel(V), fpsH);
            if ~exist(logF, 'file') || opt.Redo
                dedupAvi(T.videos{s}, out, 'Write', false);
            else
                fprintf('  already checked (dedup_log.mat), using it\n');
            end
            L = load(logF);
            kept = L.D.keptFraction(:);
            bad = find(abs(kept - 0.2) > 0.02);
            % largest changes
            vv = []; ff = []; dd = [];
            for k = 1:numel(L.diffs)
                d = L.diffs{k}; ok = isfinite(d) & d > L.opt.Threshold;
                vv = [vv, k * ones(1, sum(ok))]; ff = [ff, find(ok)]; dd = [dd, d(ok)]; %#ok<AGROW>
            end
            med = median(dd); [~, o] = sort(dd, 'descend'); o = o(dd(o) > opt.Factor * med);
            o = o(1:min(end, opt.MaxList));
            % session time of each video (nominal rate, no gaps)
            nF = L.D.frames(:); vStart = [0; cumsum(nF(1:end - 1))] / fpsH;
            st = NaN;
            if ismember('startTime', T.Properties.VariableNames) && ~isempty(T.startTime{s})
                try, st = datenum(T.startTime{s}, 'yyyy-mm-dd HH:MM:SS'); catch, end
            end
            nLook = 0;
            for j = o
                vid = fullfile(V(vv(j)).folder, V(vv(j)).name);
                b0 = brightness(vid, max(1, ff(j) - 1)); b1 = brightness(vid, ff(j));
                ratio = b1 / b0;
                if ratio > 1.3 || ratio < 1 / 1.3
                    kind = sprintf('light %s (brightness %.0f -> %.0f)', ternary(ratio > 1, 'ON?', 'OFF?'), b0, b1);
                else
                    kind = sprintf('LOOK: no brightness change (%.0f -> %.0f): join or disturbance?', b0, b1); nLook = nLook + 1;
                end
                tS = vStart(vv(j)) + (ff(j) - 1) / fpsH;
                clk = ''; if isfinite(st), clk = datestr(st + tS / 86400, 'dd mmm HH:MM:SS'); end
                fprintf('  video %2d (%s) frame %6d, %6.1f min into session %s: change %.1f (x%.0f median) - %s\n', ...
                        vv(j), V(vv(j)).name, ff(j), tS / 60, clk, dd(j), dd(j) / med, kind);
                chRows(end + 1, :) = {name, V(vv(j)).name, ff(j), round(tS / 60, 1), clk, round(dd(j), 2), round(dd(j) / med, 1), kind}; %#ok<AGROW>
            end
            if isempty(bad), keptTxt = 'all ~20%'; else
                keptTxt = sprintf('CHECK videos %s (kept %s)', mat2str(bad'), mat2str(round(100 * kept(bad)') / 100));
            end
            fprintf('  new images per video: %s; %d large change(s), %d without brightness change\n', keptTxt, numel(o), nLook);
            sessRows(end + 1, :) = {name, numel(V), fpsH, round(100 * mean(kept), 1), numel(o), nLook, keptTxt}; %#ok<AGROW>
        end
    end
    R.sessions = cell2table(sessRows, 'VariableNames', {'session', 'videos', 'fps', 'keptPct', 'largeChanges', 'toLookAt', 'keptCheck'});
    if isempty(chRows), chRows = cell(0, 8); end
    R.changes = cell2table(chRows, 'VariableNames', {'session', 'video', 'frame', 'minutesIn', 'clockNominal', 'change', 'xMedian', 'kind'});
    fprintf('\n===== SUMMARY =====\n'); disp(R.sessions)
    fprintf(['Expected: ~20%% new images in every video; light switches at lights-off / lights-on.\n', ...
             'Open every LOOK line in the video: animals jumping to new places at once = JOIN (send me the line).\n']);
    xf = fullfile(checkRoot, 'join_check.xlsx');
    try
        writetable(R.sessions, xf, 'Sheet', 'sessions'); writetable(R.changes, xf, 'Sheet', 'changes');
        fprintf('Saved %s\n', xf);
    catch err
        fprintf('Could not save %s: %s\n', xf, err.message);
    end
end


function b = brightness(file, i)
    f = readFrameSafe(file, i); f = double(f(:, :, 1));
    b = median(f(:));
end


function o = ternary(c, a, b)
    if c, o = a; else, o = b; end
end
