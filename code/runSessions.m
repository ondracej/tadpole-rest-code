function out = runSessions(sessions, varargin)
%RUNSESSIONS  Drift analysis of all sessions, SLEAP check, then the
%by-hour (nightProfile) and by-day (dayProfile) summaries.
%
%   out = runSessions('sessions.xlsx')    % or a .csv file
%   out = runSessions(T)                 % a table with the same columns
%   out = runSessions('sessions.csv', 'Drift', 30, 'Only', {'G4_0731'})
%
%   One row per recording session. Columns:
%     name        short label, e.g. G4_0731
%     group       group label (sessions of the same animals share it)
%     videos      the session's videos: a folder (every .avi in it), one
%                 .avi file, or a pattern such as D:\5Tad\5Tadpoles_0707*.avi
%                 (several separated by ;)
%     outFolder   results folder of this session (keep the one you already
%                 use: roi.mat, seeds.mat, exclude_extra.mat,
%                 motion_check.mat there are reused)
%     startTime   clock time of the first frame, 'yyyy-mm-dd HH:MM:SS'
%                 Empty: taken from the first video's file name
%                 (..._20190729_12-59_001.avi -> 12:59, to the minute). The
%                 other videos follow from their frame counts (2 h each).
%     placed      when the animals were put in the dish, same format
%                 (empty: the start of the group's first session)
%     h5Folder    SLEAP .h5 folder (empty: no SLEAP check)
%     keptFolder  folder with the _kept.txt logs (empty if SLEAP ran on the
%                 original videos)
%     nAnimals    optional, animals in the dish (default 10)
%     bodyScale   optional, default 1 (about 2 for the 3-animal group)
%     fps         optional: real frames per second, if the files claim a
%                 wrong frame rate (check the printed hours of video)
%     excludeDark optional: 0 = no automatic exclusion of large dark objects
%                 (sessions without speaker/earphone)
%     phase       optional: 'light' or 'dark' = the whole session is in this
%                 phase (when image brightness is misleading, e.g. the camera
%                 aperture was changed); empty = from the image brightness.
%                 To split a session at a light switch, give it two rows
%                 (videos before / after), each with its phase and start time.
%
%   Per session (skipped if its drift.mat is newer than the settings, see
%   'Redo'):
%     groupActivity(videos, 'OutFolder', outFolder, 'StartTime', startTime,
%                   'Drift', Drift, 'Sleap', {h5Folder, keptFolder},
%                   'SeedFromSleap', SeedFromSleap, ...)
%   then nightProfile and dayProfile over all sessions, saved in
%   'OutFolder' (default 'allSessions_results').
%
%   Before the first run of a NEW session: open it once with
%   groupActivity(videos, 'OutFolder', outFolder, 'Preview', 3) to draw the
%   dish circle and check detections (and 'DrawExclude', true if needed).
%   With SLEAP data, 'SeedFromSleap' replaces clicking seed frames.
%
%   Options
%     'Drift'          seconds between drift samples (default 30)
%     'SeedFromSleap'  SLEAP frames per phase used as seeds (default 5;
%                      only if the session has no seeds.mat)
%     'Only'           names of sessions to (re)analyse (default all)
%     'Redo'           true: recompute drift.mat even if it exists
%     'GroupArgs'      extra groupActivity arguments for all sessions,
%                      e.g. {'InPlacePx', 7}
%     'LightsOff', 'LightsOn', 'BinH', 'DarkHours'   passed on
%     'OutFolder'      default 'allSessions_results'
%     'Plot'           default true
%     'RequireSeeds'   default true: a session without its own seed clicks
%                      (and without SLEAP data) is skipped, not run on defaults
%     'VideoStarts'    .xlsx or .csv (or a cell list of several) with the recorded start time of every video,
%                      columns: video (file name), start ('yyyy-mm-dd
%                      HH:MM:SS'). Gaps between videos (camera off) are then
%                      placed correctly; startTime may be left empty.

    p = inputParser;
    p.addParameter('Drift', 30);
    p.addParameter('SeedFromSleap', 5);
    p.addParameter('Only', {});
    p.addParameter('Redo', false);
    p.addParameter('GroupArgs', {});
    p.addParameter('LightsOff', '20:38:00');       % measured in the videos of all groups
    p.addParameter('LightsOn', '08:31:00');
    p.addParameter('BinH', 1);
    p.addParameter('DarkHours', [0 24]);
    p.addParameter('OutFolder', 'allSessions_results');
    p.addParameter('Plot', true);
    p.addParameter('RequireSeeds', true);
    p.addParameter('VideoStarts', '');
    p.parse(varargin{:});
    opt = p.Results;

    T = readSessions(sessions);
    if ~exist(opt.OutFolder, 'dir'), mkdir(opt.OutFolder); end
    n = numel(T);
    fprintf('%d sessions\n', n);
    VS = {};
    if ~isempty(opt.VideoStarts)
        vsF = opt.VideoStarts; if ~iscell(vsF), vsF = {vsF}; end     % one file or several
        VT = [];
        for q = 1:numel(vsF)
            Tq = readTab(vsF{q}); Tq = Tq(:, {'video', 'start'});
            if isa(Tq.start, 'datetime'), Tq.start = cellstr(datestr(Tq.start, 'yyyy-mm-dd HH:MM:SS'));
            elseif isnumeric(Tq.start), Tq.start = cellstr(datestr(Tq.start, 'yyyy-mm-dd HH:MM:SS')); end
            Tq.video = cellstr(Tq.video);
            if isempty(VT), VT = Tq; else, VT = [VT; Tq]; end %#ok<AGROW>
        end
        if isa(VT.start, 'datetime'), st = datenum(VT.start);
        elseif isnumeric(VT.start), st = VT.start;
        else, st = cellfun(@toDatenum, VT.start); end
        VS = {cellstr(VT.video), st};
        fprintf('%d video start times read from %s\n', numel(VS{1}), strjoin(cellfun(@char, vsF, 'UniformOutput', false), ', '));
    end
    files = cell(1, n); t0 = nan(1, n); placed = nan(1, n);
    for s = 1:n
        t0(s) = toDatenum(T(s).startTime);
        if isnan(t0(s)) && ~isempty(VS)                  % first video of the session
            L = aviDir(T(s).videos);
            j = find(ismember(lower(regexprep(VS{1}, '^.*[\\/]|\.avi$', '')), ...
                              lower(regexprep({L.name}, '\.avi$', ''))));
            if ~isempty(j), t0(s) = min(VS{2}(j)); end
        end
        if isnan(t0(s))                                  % from the file name: ..._20190729_12-59_001.avi
            L = aviDir(T(s).videos);
            tok = regexp(sort({L.name}), '(\d{8})_(\d{2})-(\d{2})', 'tokens', 'once');
            tok = tok(~cellfun(@isempty, tok));
            if ~isempty(tok)
                t0(s) = datenum([tok{1}{1}, tok{1}{2}, tok{1}{3}], 'yyyymmddHHMM');
                fprintf('Session %s: start time from the file name, %s (to the minute)\n', ...
                        T(s).name, datestr(t0(s), 'yyyy-mm-dd HH:MM'));
            end
        end
    end
    for s = 1:n                                          % placed: default = group's first start
        placed(s) = toDatenum(T(s).placed);
        if isnan(placed(s))
            g = strcmp({T.group}, T(s).group);
            placed(s) = min(t0(g));
            if s == find(g, 1)
                fprintf('Group %s: put in at the start of its first session (%s)\n', T(s).group, ...
                        datestr(placed(s), 'yyyy-mm-dd HH:MM'));
            end
        end
    end
    for s = 1:n
        S = T(s);
        if isnan(t0(s)), error('runSessions:start', 'No start time for session %s.', S.name); end
        files{s} = fullfile(S.outFolder, 'drift.mat');
        doIt = (isempty(opt.Only) || any(strcmp(opt.Only, S.name))) && ...
               (opt.Redo || ~exist(files{s}, 'file'));
        if ~doIt
            if exist(files{s}, 'file'), fprintf('\n== %s: drift.mat exists, using it\n', S.name);
            else, fprintf('\n== %s: skipped (not in ''Only'')\n', S.name); end
            continue
        end
        fprintf('\n== %s (%s) ==========================================\n', S.name, S.group);
        args = {'OutFolder', S.outFolder, 'StartTime', t0(s), 'Drift', opt.Drift, 'Plot', false};
        if ~isempty(VS)                                  % only for sessions whose videos are all listed
            L = aviDir(S.videos);
            have = ismember(lower(regexprep({L.name}, '\.avi$', '')), ...
                            lower(regexprep(VS{1}, '^.*[\\/]|\.avi$', '')));
            if all(have)
                args = [args, {'VideoStartTimes', VS}]; %#ok<AGROW>
            elseif any(have)
                error('runSessions:videostarts', ['Session %s: %d of its %d videos have no row in the VideoStarts file ', ...
                      '(e.g. %s). Add them, or check the names.'], S.name, sum(~have), numel(have), L(find(~have, 1)).name);
            else
                fprintf('  (no VideoStarts rows for this session: its videos are placed back to back from startTime)\n');
            end
        end
        if isfield(S, 'bodyScale') && ~isempty(S.bodyScale) && isfinite(S.bodyScale) && S.bodyScale ~= 1
            args = [args, {'BodyScale', S.bodyScale}]; %#ok<AGROW>
        end
        if isfield(S, 'nAnimals') && ~isempty(S.nAnimals) && isfinite(S.nAnimals)
            args = [args, {'NAnimals', S.nAnimals}]; %#ok<AGROW>
        end
        if isfield(S, 'excludeDark') && ~isempty(S.excludeDark) && isnumeric(S.excludeDark) && isfinite(S.excludeDark)
            args = [args, {'ExcludeDark', S.excludeDark}]; %#ok<AGROW>
        end
        if isfield(S, 'fps') && ~isempty(S.fps) && isnumeric(S.fps) && isfinite(S.fps)
            args = [args, {'FrameRate', S.fps}]; %#ok<AGROW>
        end
        switch sheetPhase(S)
            case 'light', args = [args, {'PhaseThreshold', -Inf}]; %#ok<AGROW>
                fprintf('  phase fixed by the sheet: all LIGHT\n');
            case 'dark',  args = [args, {'PhaseThreshold', Inf}]; %#ok<AGROW>
                fprintf('  phase fixed by the sheet: all DARK\n');
        end
        if ~isempty(S.h5Folder)
            args = [args, {'Sleap', {S.h5Folder, S.keptFolder}, 'SeedFromSleap', opt.SeedFromSleap}]; %#ok<AGROW>
        elseif ~ownSeeds(S)
            fprintf(['   SKIPPED: no seed clicks from this session''s own videos in %s.\n', ...
                     '   Click them first: groupActivity(''%s'', ''OutFolder'', ''%s'', ''Seed'', 5)\n', ...
                     '   (or run with ''RequireSeeds'', false to use default settings)\n'], ...
                    S.outFolder, S.videos, S.outFolder);
            if opt.RequireSeeds, continue; end
        end
        groupActivity(S.videos, args{:}, opt.GroupArgs{:});
    end
    have = cellfun(@(f) exist(f, 'file') == 2, files);
    if ~any(have), error('runSessions:none', 'No drift.mat to summarise.'); end
    if ~opt.Redo && ~isempty(opt.Only)
        fprintf('\n(summaries include all sessions with a drift.mat)\n');
    end
    fprintf('\n================ BY HOUR AFTER LIGHTS-OFF =================\n');
    out.night = nightProfile(files(have), t0(have), 'LightsOff', opt.LightsOff, 'LightsOn', opt.LightsOn, ...
                             'BinH', opt.BinH, 'Names', {T(have).name}, ...
                             'OutFolder', fullfile(opt.OutFolder, 'nightProfile'), 'Plot', opt.Plot);
    fprintf('\n================ BY DAY IN THE SETUP ======================\n');
    out.days = dayProfile(files(have), t0(have), 'Group', {T(have).group}, 'Placed', placed(have), ...
                          'LightsOff', opt.LightsOff, 'LightsOn', opt.LightsOn, 'DarkHours', opt.DarkHours, ...
                          'OutFolder', fullfile(opt.OutFolder, 'dayProfile'), 'Plot', opt.Plot);
    % SLEAP check, all sessions together
    out.sleap = struct();
    for s = find(have)
        tmp = load(files{s});
        if isfield(tmp.D, 'sleapCheck') && ~isempty(fieldnames(tmp.D.sleapCheck))
            out.sleap.(matlab.lang.makeValidName(T(s).name)) = tmp.D.sleapCheck;
        end
    end
    printSleapOverview(out.sleap);
    save(fullfile(opt.OutFolder, 'allSessions.mat'), 'out');
end


% =========================================================================
function T = readSessions(x)
    if ischar(x) || isstring(x), x = readTab(char(x)); end
    if isa(x, 'table'), x = table2struct(x); end
    T = x(:)';
    need = {'name', 'group', 'videos', 'outFolder', 'startTime'};
    for k = 1:numel(need)
        if ~isfield(T, need{k}), error('runSessions:column', 'Column ''%s'' missing.', need{k}); end
    end
    opt = {'placed', 'h5Folder', 'keptFolder'};
    for k = 1:numel(opt)
        if ~isfield(T, opt{k}), [T.(opt{k})] = deal(''); end
    end
    for s = 1:numel(T)                                   % spaces around Excel entries
        fn = fieldnames(T);
        for k = 1:numel(fn)
            if ischar(T(s).(fn{k})) || isstring(T(s).(fn{k})), T(s).(fn{k}) = strtrim(char(T(s).(fn{k}))); end
        end
    end
    for s = 1:numel(T)                                   % NaN / missing -> ''
        for k = 1:numel(opt)
            v = T(s).(opt{k});
            if isnumeric(v) && (isempty(v) || all(isnan(v))), T(s).(opt{k}) = ''; end
        end
        if isnumeric(T(s).group), T(s).group = sprintf('%g', T(s).group); end
        if isnumeric(T(s).name), T(s).name = sprintf('%g', T(s).name); end
    end
end


function ok = ownSeeds(S)
% true if seeds.mat holds clicks on this session's own videos
    ok = false;
    f = fullfile(S.outFolder, 'seeds.mat');
    if ~exist(f, 'file'), return; end
    tmp = load(f);
    if ~isfield(tmp, 'S') || isempty(tmp.S), return; end
    L = aviDir(S.videos);
    [~, a] = cellfun(@fileparts, strrep({tmp.S.video}, '\', '/'), 'UniformOutput', false);
    [~, b] = cellfun(@fileparts, {L.name}, 'UniformOutput', false);
    ok = any(ismember(lower(a), lower(b)));
end


function T = readTab(f)
% Session / video-start list from .xlsx (first sheet) or .csv.
    [~, ~, ext] = fileparts(f);
    if any(strcmpi(ext, {'.csv', '.txt'}))
        T = readtable(f, 'TextType', 'char', 'Delimiter', ',');
    else
        T = readtable(f, 'TextType', 'char', 'Sheet', 1);
    end
end


function d = toDatenum(v)
    if isempty(v), d = NaN; return; end
    if isnumeric(v), d = v; return; end
    if isa(v, 'datetime'), d = datenum(v); return; end
    v = strtrim(char(v));
    if isempty(v), d = NaN; return; end
    try
        d = datenum(v, 'yyyy-mm-dd HH:MM:SS');
    catch
        d = datenum(v);                      % other date formats Excel may produce
    end
end


function printSleapOverview(C)
    names = fieldnames(C);
    if isempty(names), return; end
    fprintf('\n================ SLEAP CHECK, ALL SESSIONS =================\n');
    fprintf('  %-14s %-6s %8s %9s %9s %8s %9s %9s %9s %8s\n', 'session', 'phase', 'samples', 'SLEAP/fr', ...
            'detected', 'false/fr', 'stillOurs', 'stillAll', 'stillSLP', 'agree');
    for i = 1:numel(names)
        for ph = {'dark', 'light'}
            if ~isfield(C.(names{i}), ph{1}), continue; end
            r = C.(names{i}).(ph{1});
            fprintf('  %-14s %-6s %8d %9.1f %8.0f%% %8.2f %8.0f%% %8.0f%% %8.0f%% %7.0f%%\n', names{i}, ph{1}, ...
                    r.samples, r.sleapInAreaPerFrame, 100 * r.recall, r.falsePerFrame, 100 * r.classesOurs(1), ...
                    100 * r.classesSeeded(1), 100 * r.classesSleap(1), 100 * r.agreement);
        end
    end
    fprintf(['  stillOurs = still fraction as analysed; stillAll = every SLEAP animal followed with our\n', ...
             '  method; stillSLP = from linked SLEAP positions. If the three agree in both phases,\n', ...
             '  missed animals do not bias the result.\n']);
end

function ph = sheetPhase(S)
% sheet column 'phase': 'light' or 'dark' fixes the phase of the whole
% session (brightness is then not used); empty = from the image brightness
    ph = '';
    if ~isfield(S, 'phase'), return; end
    v = S.phase;
    if iscell(v), if isempty(v), return; end, v = v{1}; end
    if isstring(v), v = char(v); end
    if ~ischar(v), return; end
    v = lower(strtrim(v));
    if any(strcmp(v, {'light', 'dark'})), ph = v; end
end
