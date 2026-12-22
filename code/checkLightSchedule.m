function T = checkLightSchedule(sheets, varargin)
%CHECKLIGHTSCHEDULE  Rerun the summaries of several groups (runSessions,
%reusing every drift.mat, so it is fast) and collect the light switches
%seen in the images against the schedule, in one table.
%
%   T = checkLightSchedule({xls61, xls104, xls101, xls51}, ...
%           'VideoStarts', {vs61, '', '', ''}, 'Out', 'G:\Tadpoles\check\light_schedule.xlsx')
%
%   sheets       cell list of sessions sheets
%   'VideoStarts' cell list, one entry per sheet ('' = none; an entry may
%                itself be a cell list of files)
%   'Names'      group labels (default: the sheet file names)
%   'MaxMin'     switches further than this from the schedule are flagged (default 2)
%   'Out'        xlsx for the table (default: none)
%   Other options are passed on to runSessions (e.g. 'LightsOff', 'LightsOn').
%
%   T: group, file, switch (off/on), seen, schedule, offMin, flag.
%   The full printed output of each group is kept in T.Properties.UserData.
    p = inputParser; p.KeepUnmatched = true;
    p.addParameter('VideoStarts', {});
    p.addParameter('Names', {});
    p.addParameter('MaxMin', 2);
    p.addParameter('Out', '');
    p.parse(varargin{:}); opt = p.Results;
    pass = namedargs(p.Unmatched);
    if ~iscell(sheets), sheets = {sheets}; end
    n = numel(sheets);
    vs = opt.VideoStarts; if isempty(vs), vs = repmat({''}, 1, n); end
    names = opt.Names;
    if isempty(names), names = cellfun(@(s) regexprep(fileName(s), '_sessions.*$', ''), sheets, 'UniformOutput', false); end
    rows = {}; logs = struct();
    for k = 1:n
        args = pass;
        if ~isempty(vs{k}), args = [{'VideoStarts', vs{k}}, args]; end %#ok<AGROW>
        fprintf('== %s ... ', names{k}); t0 = tic;
        try
            txt = evalc('runSessions(sheets{k}, args{:})');
        catch err
            fprintf('FAILED: %s\n', err.message);
            rows(end + 1, :) = {names{k}, '', '', '', '', NaN, ['FAILED: ' err.message]}; %#ok<AGROW>
            continue
        end
        logs.(matlab.lang.makeValidName(names{k})) = txt;
        L = regexp(txt, '(?m)^\s*([^\n]+?): lights (off|on) +seen at ([^\n]+?) \(schedule ([^\n]+?), ([+-]?\d+) min\)( +-> ignored)?', 'tokens');
        fprintf('%d switches seen (%.0f s)\n', numel(L), toc(t0));
        for j = 1:numel(L)
            d = str2double(L{j}{5}); fl = '';
            if abs(d) > opt.MaxMin, fl = 'CHECK'; end
            if numel(L{j}) >= 6 && ~isempty(strtrim(L{j}{6})), fl = 'ignored (off schedule)'; end
            rows(end + 1, :) = {names{k}, shortName(L{j}{1}), L{j}{2}, L{j}{3}, L{j}{4}, d, fl}; %#ok<AGROW>
        end
        if isempty(L)
            rows(end + 1, :) = {names{k}, '', '', '', '', NaN, 'no switch seen'}; %#ok<AGROW>
        end
    end
    if isempty(rows), rows = cell(0, 7); end
    T = cell2table(rows, 'VariableNames', {'group', 'file', 'switch', 'seen', 'schedule', 'offMin', 'flag'});
    T.Properties.UserData = logs;
    fprintf('\n'); disp(T)
    nBad = sum(strcmp(T.flag, 'CHECK'));
    nIgn = sum(strcmp(T.flag, 'ignored (off schedule)'));
    if nIgn > 0
        fprintf(['%d switch(es) more than 2 h off the schedule were ignored by the summaries (brief darkening, lamp\n', ...
                 'changes): samples whose image phase disagrees with the schedule there are left out.\n'], nIgn);
    end
    if nBad == 0
        fprintf('All switches within %g min of the schedule.\n', opt.MaxMin);
    else
        fprintf('%d switch(es) more than %g min off the schedule: see the CHECK rows.\n', nBad, opt.MaxMin);
    end
    if ~isempty(opt.Out)
        try, writetable(T, opt.Out); fprintf('Saved %s\n', opt.Out);
        catch err, fprintf('Could not save %s: %s\n', opt.Out, err.message); end
    end
end


function c = namedargs(s)
    f = fieldnames(s); c = cell(1, 2 * numel(f));
    for i = 1:numel(f), c{2 * i - 1} = f{i}; c{2 * i} = s.(f{i}); end
end


function n = fileName(p)
    [~, n] = fileparts(p);
end


function s = shortName(f)
% session folder of a drift.mat path, else the name as printed
    f = strtrim(f); [d, n] = fileparts(f);
    if strcmpi(n, 'drift') && ~isempty(d), [~, s] = fileparts(d); else, s = f; end
end
