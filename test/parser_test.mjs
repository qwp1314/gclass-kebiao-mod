import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import parser from '../assets/config/parser.js';

// Tiny DOM shim for testing parseKingoReportDocument in Node.js without external packages
function makeNode(tag, attrs, innerHTML, children = []) {
  return {
    tagName: tag.toUpperCase(),
    attrs,
    innerHTML,
    outerHTML: `<${tag}${attrs ? ' ' + attrs : ''}>${innerHTML}</${tag}>`,
    get textContent() {
      return innerHTML.replace(/<[^>]+>/g, '');
    },
    querySelectorAll(selector) {
      const s = selector.toLowerCase();
      const out = [];
      function walk(node) {
        for (const ch of node.children) {
          if (ch.tagName.toLowerCase() === s) out.push(ch);
          walk(ch);
        }
      }
      walk({ children });
      return out;
    },
    children,
  };
}

function td(html) {
  const divs = [];
  const divRegex = /<div\b([^>]*)>([\s\S]*?)<\/div>/gi;
  let m;
  while ((m = divRegex.exec(html)) !== null) {
    divs.push(makeNode('div', m[1].trim(), m[2]));
  }
  return makeNode('td', '', html, divs);
}

function tr(cells) {
  return makeNode('tr', '', cells.map((c) => c.outerHTML).join(''), cells);
}

function table(rows) {
  return makeNode('table', '', rows.map((r) => r.outerHTML).join(''), rows);
}

// 1. Test expandWeeks
assert.deepEqual(parser.expandWeeks('1-4,7-9'), [1, 2, 3, 4, 7, 8, 9]);
assert.deepEqual(
  parser.expandWeeks('1-3,6-10,12-16', '双'),
  [2, 6, 8, 10, 12, 14, 16]
);
assert.deepEqual(parser.expandWeeks('1-5', '单'), [1, 3, 5]);
assert.deepEqual(parser.expandWeeks('6'), [6]);

// 2. Test computeSemesterStartMonday (same year & cross-year Jan)
assert.equal(
  parser.computeSemesterStartMonday(14, '11-30', '2026-12-06T12:00:00Z'),
  '2026-08-31'
);
assert.equal(
  parser.computeSemesterStartMonday(19, '01-04', '2027-01-06T12:00:00Z'),
  '2026-08-31'
);

// 2b. Exam time is read literally from the exam table text (year/month/day/time)
{
  const examTime = parser.parseExamTime('2026-01-09(19周 星期五)08:00-09:40');
  assert.equal(examTime.date, '2026-01-09');
  assert.equal(examTime.startTime, '08:00');
  assert.equal(examTime.endTime, '09:40');
  const older = parser.parseExamTime('2024-01-09(19周 星期二)08:00-09:40');
  assert.equal(older.date, '2024-01-09');
  const cn = parser.parseExamTime('2026年01月13日(20周 星期二)16:30-18:10');
  assert.equal(cn.date, '2026-01-13');
  assert.equal(cn.startTime, '16:30');
  assert.equal(cn.endTime, '18:10');
}

// 3. Test real GDBTU Kingo Table 1 (with rowspan="2", 4-period dedup, 双周, multi-course cell) + Table 2
const emptyCell = () => td('<div class="div_nokb" id="k71"></div>');

const gridTable = table([
  // Header row (8 cells: colspan=2 + 7 days)
  tr([
    td(''),
    td('星期一'),
    td('星期二'),
    td('星期三'),
    td('星期四'),
    td('星期五'),
    td('星期六'),
    td('星期日'),
  ]),
  // Row 1 (9 cells: 上午 + 一 + Mon..Sun)
  tr([
    td('<b>上午</b>'),
    td('<b>一</b>'),
    // Mon: two overlapping entries in one cell
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">前端开发技术（JsJq）</font>张老师 1-4,7-17[1-2]明辨楼302 软件体系架构设计实训室</div>' +
        '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">前端开发技术（JsJq）</font>张老师 18[1-2]明辨楼302 软件体系架构设计实训室</div>'
    ),
    // Tue: single normal course
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">马克思主义基本原理</font>李老师 1-4,7-16[1-2]致知楼205</div>'
    ),
    emptyCell(),
    // Thu: 4-period block 6[1-4] (will also be duplicated in Row 2!)
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">认知实习与社会实践</font>王老师 6[1-4]校外实习基地10</div>'
    ),
    // Fri: even week 双
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">大学英语（三）</font>赵老师 1-3,6-10,12-16 双 [1-2]信义楼304</div>'
    ),
    emptyCell(),
    emptyCell(),
  ]),
  // Row 2 (8 cells because 上午 has rowspan=2: 二 + Mon..Sun)
  tr([
    td('<b>二</b>'),
    emptyCell(),
    emptyCell(),
    emptyCell(),
    // Thu: duplicated 6[1-4] + two other courses
    td(
      '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">数据结构与算法分析</font>陈老师 10[3-4]明辨楼404 信息安全实训室</div>' +
        '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">认知实习与社会实践</font>王老师 6[1-4]校外实习基地10</div>' +
        '<div style="padding-bottom:5px;clear:both;"><font style="font-weight: bolder">高等数学A（一）</font>刘老师 2-4,6,10-18[3-4]信义楼405</div>'
    ),
    emptyCell(),
    emptyCell(),
    emptyCell(),
  ]),
]);

const summaryTable = table([
  tr([
    td('上课班级代码'),
    td('课程'),
    td('总学时'),
    td('学分'),
    td('修读性质'),
    td('任课教师'),
    td('选课状态'),
    td('上课时间地点'),
  ]),
  tr([
    td('0006210-061'),
    td('[0006210]大学美育'),
    td('16'),
    td('1.0'),
    td('初修'),
    td(''),
    td('已选中'),
    td('1-16周'),
  ]),
  tr([
    td('030645-003'),
    td('[030645]前端开发技术（JsJq）'),
    td('64'),
    td('4.0'),
    td('初修'),
    td('[001]张老师'),
    td('已选中'),
    td('1-4,7-17周 一[1-2] 明辨楼302'),
  ]),
]);

const doc = {
  querySelectorAll(sel) {
    if (sel.toLowerCase() === 'table') return [gridTable, summaryTable];
    return [];
  },
};

const result = parser.parseKingoReportDocument(doc);

// Expect exactly 7 unique slotted courses (2 Mon + 1 Tue + 3 Thu [6[1-4] deduped!] + 1 Fri)
assert.equal(result.courses.length, 7, `Expected 7 courses, got ${result.courses.length}`);

// Check Mon course enrichment from Table 2
const monJs = result.courses.find(
  (c) => c.dayOfWeek === 1 && c.weeks.includes(17)
);
assert.ok(monJs);
assert.equal(monJs.name, '前端开发技术（JsJq）');
assert.equal(monJs.teacher, '张老师');
assert.equal(monJs.startPeriod, 1);
assert.equal(monJs.endPeriod, 2);
assert.equal(monJs.location, '明辨楼302 软件体系架构设计实训室');
assert.equal(monJs.courseCode, '030645');
assert.equal(monJs.credits, '4.0');

// Check Fri even-week course
const friEng = result.courses.find((c) => c.dayOfWeek === 5);
assert.ok(friEng);
assert.equal(friEng.parity, 'even');
assert.deepEqual(friEng.weeks, [2, 6, 8, 10, 12, 14, 16]);
assert.equal(friEng.location, '信义楼304');

// Check Thu 4-period dedup
const internships = result.courses.filter((c) => c.name === '认知实习与社会实践');
assert.equal(internships.length, 1);
assert.equal(internships[0].startPeriod, 1);
assert.equal(internships[0].endPeriod, 4);
assert.deepEqual(internships[0].weeks, [6]);

// Check unslotted course in Table 2
assert.equal(result.unslottedCourses.length, 1);
assert.equal(result.unslottedCourses[0].name, '大学美育');
assert.equal(result.unslottedCourses[0].courseCode, '0006210');
assert.equal(result.unslottedCourses[0].timeLocation, '1-16周');

// 4. Kingo list-view endpoint parser (main conversation verified method)
{
  // 第 11 节在作息表内（星湖 1..11），不能被当作无效节次丢到未排课
  const seg11 = parser.parseKingoListTimeLocationSegment(
    '1-16周 五[10-11] 信义楼304'
  );
  assert.ok(seg11);
  assert.equal(seg11.startPeriod, 10);
  assert.equal(seg11.endPeriod, 11);
  assert.equal(
    parser.parseKingoListTimeLocationSegment('1-16周 五[0-1] 信义楼304'),
    null
  );
  assert.equal(
    parser.parseKingoListTimeLocationSegment('1-16周 五[8-7] 信义楼304'),
    null
  );

  const seg = parser.parseKingoListTimeLocationSegment(
    '3,9,12-14周 六[3-4] 教学楼2-302 大数据技术基础实训室（二）(54)'
  );
  assert.ok(seg);
  assert.deepEqual(seg.weeks, [3, 9, 12, 13, 14]);
  assert.equal(seg.dayOfWeek, 6);
  assert.equal(seg.startPeriod, 3);
  assert.equal(seg.endPeriod, 4);
  assert.equal(seg.location, '教学楼2-302 大数据技术基础实训室（二）');

  const listHtml = readFileSync(
    new URL('./fixtures/gdbtu_kb_list.html', import.meta.url),
    'utf8'
  );
  const listResult = parser.parseKingoListHtml(listHtml);
  assert.equal(listResult.courses.length, 55);
  assert.equal(listResult.unslottedCourses.length, 2);
  assert.equal(listResult.unslottedCourses[0].name, '走近大诗人');
  assert.equal(listResult.unslottedCourses[0].timeLocation, '1-16周');

  const sensing = listResult.courses.find((c) => c.name === '智能传感与检测技术');
  assert.ok(sensing);
  assert.equal(sensing.courseCode, '0922075');
  assert.equal(sensing.credits, '3.0');
  assert.equal(sensing.teacher, '陈景佳');
  assert.equal(sensing.dayOfWeek, 3);
  assert.equal(sensing.location, '教学楼2-211 传感器与检测技术实验室');

  const twoTeachers = listResult.courses.find(
    (c) => c.name === '运动控制综合实训'
  );
  assert.ok(twoTeachers);
  assert.equal(twoTeachers.teacher, '陈华龙 李树鸿');

  const studyWeeks = listResult.courses.find(
    (c) => c.name === '组态软件及应用' && c.dayOfWeek === 7
  );
  assert.ok(studyWeeks);
  assert.deepEqual(studyWeeks.weeks, [1, 2]);
  assert.equal(studyWeeks.dayOfWeek, 7);

  // params = Base64("xn=2026&xq=0&xh=学号") 与 #xh 读取
  const fakeDoc = (values) => ({
    getElementById(id) {
      return values[id] ? { value: values[id] } : null;
    },
    querySelector() {
      return null;
    },
  });
  const reqParams = parser.extractKingoListRequestParams(
    fakeDoc({ xh: '202400000000' }),
    fakeDoc({ xn: '2026', xq_m: '0' })
  );
  assert.ok(reqParams);
  assert.equal(reqParams.xn, '2026');
  assert.equal(reqParams.xq, '0');
  assert.equal(
    reqParams.b64,
    Buffer.from('xn=2026&xq=0&xh=202400000000').toString('base64')
  );
}


// 5. 读取学期 / 当前周 / 总周数 / 作息表（v2.3.0.5）
{
  const options = [];
  for (let i = 1; i <= 20; i++) options.push({ value: String(i), textContent: `第${i}周` });
  const jxz = {
    value: '16',
    selectedIndex: 15,
    options,
    querySelectorAll: (sel) => (sel === 'option' ? options : []),
  };
  const homeDoc = {
    getElementById(id) {
      if (id === 'jxz') return jxz;
      if (id === 'yearterm') return { textContent: '2026-2027学年第一学期' };
      return null;
    },
    querySelector: () => null,
    querySelectorAll: () => [],
    body: { textContent: '当前第16周 一 12-14 第16教学周' },
  };
  const cal = parser.extractCalendarFromHomesDocument(
    homeDoc,
    '2026-12-20T04:00:00Z'
  );
  assert.ok(cal);
  assert.equal(cal.currentWeek, 16);
  assert.equal(cal.totalWeeks, 20);
  assert.equal(cal.semesterName, '2026-2027学年第一学期');
  assert.equal(cal.startMonday, '2026-08-31');

  const shellValues = {
    xn: { value: '2026' },
    xn1: { value: '2027' },
    _xq: { value: '第一学期' },
    xq: { value: '0' },
    xh: { value: '202400007889' },
  };
  const shellDoc = {
    getElementById(id) {
      return shellValues[id] || null;
    },
    querySelector: () => null,
  };
  const params = parser.extractKingoListRequestParams(shellDoc, null);
  assert.ok(params);
  assert.equal(params.semesterName, '2026-2027学年第一学期');
  assert.equal(
    params.b64,
    Buffer.from('xn=2026&xq=0&xh=202400007889').toString('base64')
  );

  const cfg = {
    semesterFallback: { name: '2026-2027学年第一学期', startMonday: '2026-08-31', totalWeeks: 20 },
    bellSchedule: [
      { period: 1, label: '第1节', section: '上午', start: '08:00', end: '08:45' },
      { period: 2, label: '第2节', section: '上午', start: '08:55', end: '09:40' },
    ],
  };
  const meta = parser.resolveSyncMetadata(params, cal, cfg);
  assert.equal(meta.semesterName, '2026-2027学年第一学期');
  assert.equal(meta.currentWeek, 16);
  assert.equal(meta.totalWeeks, 20);
  assert.equal(meta.semesterStartMonday, '2026-08-31');
  assert.equal(meta.bellSchedule.length, 2);
  assert.equal(meta.bellSchedule[0].start, '08:00');

  // 旧页面偶发 30 周选项时，不采纳为正式总周数，回落官方 20 周
  const bad = parser.resolveSyncMetadata(null, { currentWeek: 5, totalWeeks: 30 }, cfg);
  assert.equal(bad.totalWeeks, 20);
  assert.equal(bad.semesterName, '2026-2027学年第一学期');
}

// 8. 菜单点击后个人课表页没加载：重试帧必须是 WAITING_REPORT，
// 不能是 WAITING_HOMEPAGE（Dart 首页等待计数到 5 会抢先直跳，
// 跳过「先重试一次再直跳」）。
{
  const deskDoc = {
    getElementById: () => null,
    querySelector: () => null,
    querySelectorAll: () => [],
    body: { textContent: '' },
  };
  globalThis.window = {
    location: { href: 'https://vpn.example/frame/homes.action' },
    __GDBTU_CLICKED_S203__: true,
    __GDBTU_CLICKED_KB__: true,
    __GDBTU_KB_CLICK_AT__: Date.now() - 4000,
    __GDBTU_KB_CLICK_TRIES__: 1,
  };
  globalThis.document = {
    title: '',
    body: { textContent: '' },
    getElementById: (id) =>
      id === 'frmDesk' ? { contentDocument: deskDoc } : null,
    querySelector: () => null,
    querySelectorAll: () => [],
  };
  const cfg = {
    urls: {
      pcHomeMarker: '/frame/homes.action',
      pcTimetableUrl: 'https://vpn.example/student/xkjg.wdkb.jsp?menucode=S20301',
    },
  };
  const retry = parser.probeWebViewState(cfg, 'timetable');
  assert.equal(retry.stage, 'WAITING_REPORT');
  assert.equal(globalThis.window.__GDBTU_CLICKED_S203__, false);
  // 下一轮探针走未点击分支：菜单仍找不到时才给首页直跳兜底
  const waiting = parser.probeWebViewState(cfg, 'timetable');
  assert.equal(waiting.stage, 'WAITING_HOMEPAGE');
  assert.equal(waiting.fallbackUrl, cfg.urls.pcTimetableUrl);
  delete globalThis.window;
  delete globalThis.document;
}

console.log('ALL PARSER TESTS PASSED! Parsed courses:', result.courses.length, 'Unslotted:', result.unslottedCourses.length);
