const examBatchesHtml = '''
<form action="/eams/stdExamTable.action" method="post">
<select name="examBatch.id" id="examBatchId">
<option value="31" selected>单科</option>
<option value="32">单科</option>
<option value="33">期末</option>
<option value="33">重复选项</option>
</select>
<input type="hidden" name="semester.id" value="">
<script>jQuery("#semesterBar123Semester").semesterCalendar({empty:"false",onChange:"",value:"42"},"");</script>
</form>
<table><tbody><tr><td>仅上课列表</td></tr></tbody></table>
''';

String examSelectionHtml(String batch) {
  final form = examBatchesHtml
      .replaceFirst('value="31" selected', 'value="31"')
      .replaceFirst('value="$batch"', 'value="$batch" selected');
  return '''
$form
<div id="contentDiv"></div>
<script>bg.ready(function(){bg.Go('/eams/stdExamTable!examTable.action?examBatch.id=$batch','contentDiv')});</script>
''';
}

String examGrid(String rows) =>
    '''
<div class="grid"><table class="gridtable">
<thead><tr><th>课程序号</th><th>课程名称</th><th>考试类别</th>
<th>考试日期</th><th>考试安排</th><th>考试地点</th>
<th>考场座位号</th><th>考试情况</th><th>其它说明</th></tr></thead>
<tbody id="grid123_data">$rows</tbody></table></div>
''';

const examRowHtml = '''
<tr><td>TEST.01</td><td>示例课程</td><td>期末考试</td>
<td>2027-01-08</td><td>09:00~11:00</td>
<td><a href="/not-requested">示例楼 101</a></td>
<td>007</td><td>正常</td><td> 带证件 </td></tr>''';

const emptyBatchRow = '<tr>  \n\t   </tr>';
