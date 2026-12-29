/// Complete local privacy policy. The text is bundled with the app so it can
/// be read without a school account or a network connection.
enum PrivacyPolicyBlockStyle { section, subheading, body, bullet, note }

class PrivacyPolicyBlock {
  const PrivacyPolicyBlock(
    this.text, [
    this.style = PrivacyPolicyBlockStyle.body,
  ]);

  final String text;
  final PrivacyPolicyBlockStyle style;
}

const privacyPolicyUpdatedAt = '2026年12月29日';
const privacyPolicyEffectiveAt = '2026年12月1日';
const privacyPolicyTitle = 'NEUQ One 隐私政策';

const privacyPolicyIntro = [
  'NEUQ One（以下简称“本应用”）是一款面向东北大学秦皇岛分校学生的独立开发、非官方开源校园应用。我们重视您的个人隐私与信息安全，并遵循最小必要原则处理您的个人信息。',
  '本政策旨在向您说明本应用如何处理、存储和保护您的个人信息，以及您如何管理相关数据。',
];

const privacyPolicyBlocks = <PrivacyPolicyBlock>[
  PrivacyPolicyBlock('一、个人信息的处理', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('1. 学校账号与身份认证', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock(
    '当您使用学校统一身份认证功能时，本应用需要您提供学号及统一身份认证密码，用于验证您的学校身份并访问相关校园服务。',
  ),
  PrivacyPolicyBlock('您的学校账号及密码由客户端直接提交至学校身份认证系统，不经过项目维护者的服务器。'),
  PrivacyPolicyBlock('本应用不会在项目服务器上建立您的个人账号档案，也不会向项目维护者上传您的学校登录凭据。'),
  PrivacyPolicyBlock('2. 个人学业信息', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock('当您使用相关功能时，本应用会从学校系统获取必要的信息，包括但不限于：'),
  PrivacyPolicyBlock('学期及课程表信息；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('课程成绩、学分及绩点信息；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('培养方案及完成情况；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('考试科目、时间、地点、座位号及相关考试说明；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('校园卡余额等相关信息。', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('上述信息在您的设备上进行处理和存储，用于提供查询、离线查看及相关功能，不会上传至项目维护者的服务器。'),
  PrivacyPolicyBlock('3. 本地用户数据', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock('您在本应用中主动添加或修改的考试安排、个性化设置等信息保存在本地设备中，用于提供相应功能。'),
  PrivacyPolicyBlock('4. 校园邮箱', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock(
    '当您使用校园邮箱功能时，本应用会通过加密连接与学校邮箱服务进行通信，以提供邮件查看、搜索、收发及附件管理等功能。',
  ),
  PrivacyPolicyBlock('邮箱客户端专用密码通过系统安全存储机制保存在本机。邮件内容、附件及邮箱凭据不会上传至项目维护者的服务器。'),

  PrivacyPolicyBlock('二、信息的存储与安全', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('1. 本地存储', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock('本应用采用本地数据存储机制，并按照学校账号隔离个人学业数据，避免不同账号之间的数据混用。'),
  PrivacyPolicyBlock('除您主动使用的学校服务、第三方服务或主动分享行为外，本应用不会将您的个人学业数据传输至其他服务。'),
  PrivacyPolicyBlock('2. 登录凭据保存', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock(
    '在支持该功能的设备上，若您主动选择“在此设备记住密码”，本应用将使用操作系统提供的安全存储机制加密保存相关登录凭据，用于教务会话恢复及相关校园服务认证。',
  ),
  PrivacyPolicyBlock('您可以随时通过应用设置删除已保存的登录凭据。'),
  PrivacyPolicyBlock('3. 安全通信', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock('本应用通过 HTTPS、TLS 等加密通信方式与相关服务交互，以降低信息在网络传输过程中泄露的风险。'),
  PrivacyPolicyBlock('我们采取合理的技术措施保护您的信息。'),

  PrivacyPolicyBlock('三、网络服务与第三方服务', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('1. 公共资源服务', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock(
    '为提供空教室查询、校园地图、学校政策及应用更新等功能，本应用使用 Microsoft Azure、Cloudflare 等服务提供的公共资源托管与分发能力。',
  ),
  PrivacyPolicyBlock('公共资源请求不包含您的学校账号、密码或个人学业数据。'),
  PrivacyPolicyBlock('相关网络服务提供方可能为保障服务运行、安全防护等目的处理 IP 地址、请求时间及其他必要的网络请求信息。'),
  PrivacyPolicyBlock('2. 学校及其他第三方服务', PrivacyPolicyBlockStyle.subheading),
  PrivacyPolicyBlock(
    '当您使用校园卡、校园邮箱、WebVPN、校园网或其他外部服务时，相关信息可能由学校或对应服务提供方按照其自身规则处理。',
  ),
  PrivacyPolicyBlock('校园卡充值及支付由学校相关服务和第三方支付平台完成，本应用不代为处理支付资金，不保存支付密码。'),
  PrivacyPolicyBlock('当您访问外部网站、打开第三方应用或使用其服务时，相关信息处理行为适用对应服务提供方的隐私政策。'),

  PrivacyPolicyBlock('四、设备权限的使用', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('本应用可能根据您所使用的功能申请以下设备权限：'),
  PrivacyPolicyBlock(
    '网络访问权限：用于学校身份认证、数据同步、公共资源获取及应用更新。',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock(
    '网络状态权限：用于识别网络连接状态及处理网络访问异常。',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock(
    '通知权限：用于课程提醒、考试冲突提醒等本地通知。',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock('精确闹钟权限：用于在指定时间发送课程提醒。', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock(
    '设备启动相关权限：用于设备重启后恢复相关提醒及桌面小组件功能。',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock('相机权限：用于校园卡相关页面中需要相机的功能。', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock(
    '文件选择与保存：用于您主动选择图片、保存邮件附件、导出课表及保存学校政策文件等操作。',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock('您可以通过设备系统设置管理相关权限。拒绝非必要权限不会影响其他不依赖该权限的功能。'),

  PrivacyPolicyBlock('五、桌面小组件与本地通知', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('为提供桌面课表、考试安排及日程提醒，本应用可能在本机生成并保存必要的课程和考试数据快照。'),
  PrivacyPolicyBlock('这些数据用于系统桌面小组件及本地通知，不会上传至项目维护者的服务器。'),
  PrivacyPolicyBlock('请注意，桌面小组件和系统通知可能在设备桌面或锁屏界面展示相关信息，您可以根据个人隐私需求调整系统设置。'),

  PrivacyPolicyBlock('六、诊断信息', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock(
    '为帮助排查应用运行过程中出现的问题，本应用仅在本机保存最近 7 天的诊断记录，最多占用 10 MB。记录可能包含以下信息。',
  ),
  PrivacyPolicyBlock('功能模块与操作阶段；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('请求耗时及网络状态；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('HTTP 状态码；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock(
    '随机跟踪标识、记录数量、错误分类和脱敏的应用代码位置。',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock('诊断记录不包含您的学校账号密码、认证凭据或个人学业数据正文。'),
  PrivacyPolicyBlock(
    '本应用不会自动上传诊断信息。您可以自主查看、清除、复制或导出相关记录（导出报告包含应用版本、系统版本及设备型号），并自行决定是否将其提供给项目维护者。',
  ),
  PrivacyPolicyBlock('提交问题反馈、日志或截图前，请注意移除其中可能包含的个人信息。'),

  PrivacyPolicyBlock('七、广告与行为追踪', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('本应用不包含商业广告、用户行为追踪或应用内用户行为统计功能。'),
  PrivacyPolicyBlock('我们不会出售您的个人信息，也不会将您的个人学业数据用于广告投放、商业营销或用户画像。'),
  PrivacyPolicyBlock('外部网站及第三方服务的信息处理行为不受本应用控制。'),

  PrivacyPolicyBlock('八、您的信息管理权利', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('您可以通过本应用或设备系统设置管理您的个人信息，包括：'),
  PrivacyPolicyBlock('查看已同步的个人学业信息；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('修改或删除本地创建的课程及考试安排；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('删除本地保存的学校登录凭据；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('清理公共资源缓存及临时文件；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('管理或撤销相关设备权限；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('退出学校身份认证；', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('通过系统设置清除应用数据。', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock('退出登录将清除相关本地登录记录及认证会话，但不一定删除此前保存的个人学业数据。'),
  PrivacyPolicyBlock(
    '如需清除本应用保存的全部本地数据，您可以通过设备系统设置执行清除应用数据操作。此前主动导出至其他位置的文件需要另行删除。',
  ),

  PrivacyPolicyBlock('九、隐私政策的更新', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('随着应用功能及服务方式的调整，本政策可能适时更新。'),
  PrivacyPolicyBlock('若个人信息处理方式发生重要变化，我们将通过应用内提示、版本更新说明或其他适当方式向您说明相关变化。'),

  PrivacyPolicyBlock('十、联系我们', PrivacyPolicyBlockStyle.section),
  PrivacyPolicyBlock('如您对本隐私政策、个人信息保护或应用安全存在疑问，欢迎通过以下渠道联系项目维护者：'),
  PrivacyPolicyBlock('官方网站：https://neuq.one', PrivacyPolicyBlockStyle.bullet),
  PrivacyPolicyBlock(
    '开源仓库：https://github.com/LTCpond/neuq-one',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock(
    '问题反馈：https://github.com/LTCpond/neuq-one/issues',
    PrivacyPolicyBlockStyle.bullet,
  ),
  PrivacyPolicyBlock(
    '涉及个人隐私或安全漏洞的问题，请优先通过 GitHub 仓库的安全漏洞报告入口进行私密反馈，避免在公开渠道提交个人敏感信息。',
  ),

  PrivacyPolicyBlock(
    'NEUQ One 为独立开发的非官方开源校园应用，与东北大学及东北大学秦皇岛分校无隶属关系。',
    PrivacyPolicyBlockStyle.note,
  ),
];
