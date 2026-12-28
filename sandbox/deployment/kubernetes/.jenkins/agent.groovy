import hudson.model.Node
import hudson.slaves.DumbSlave
import hudson.slaves.JNLPLauncher
import jenkins.model.Jenkins

// 첫 관리자 설정은 Jenkins 설치 마법사에 맡긴다.
def controller = Jenkins.get()
controller.setNumExecutors(0)
def agent = controller.getNode('aws')
if (agent == null) {
    agent = new DumbSlave('aws', '/var/lib/jenkins-agent', new JNLPLauncher())
    agent.setMode(Node.Mode.EXCLUSIVE)
    agent.setNumExecutors(1)
    agent.setLabelString('aws')
    controller.addNode(agent)
}
controller.save()

// EC2의 초기화 과정에서만 읽는다. 시크릿을 콘솔이나 Terraform 상태에 출력하지 않는다.
def secret = new File(controller.rootDir, 'secrets/aws-agent')
secret.text = agent.toComputer().getJnlpMac()
secret.setReadable(false, false)
secret.setReadable(true, true)
