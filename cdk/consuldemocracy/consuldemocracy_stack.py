import os
import subprocess

from aws_cdk import (
    Aws,
    CfnCondition,
    CfnOutput,
    CfnParameter,
    Fn,
    Stack,
    Token
)
from constructs import Construct

from oe_patterns_cdk_common.alb import Alb
from oe_patterns_cdk_common.asg import Asg
from oe_patterns_cdk_common.assets_bucket import AssetsBucket
from oe_patterns_cdk_common.aurora_cluster import AuroraPostgresql
from oe_patterns_cdk_common.db_secret import DbSecret
from oe_patterns_cdk_common.dns import Dns
from oe_patterns_cdk_common.ses import Ses
from oe_patterns_cdk_common.util import Util
from oe_patterns_cdk_common.vpc import Vpc

if "TEMPLATE_VERSION" in os.environ:
    template_version = os.environ["TEMPLATE_VERSION"]
else:
    try:
        template_version = subprocess.check_output(["git", "describe", "--always"]).strip().decode('ascii')
    except:
        template_version = "CICD"

AMI_ID = "ami-018098adea4530ee1"  # ordinary-experts-patterns-consuldemocracy-2.1.1-20261227-0459 (dev AMI)
NEXT_RELEASE_PREFIX = "v211"

class ConsuldemocracyStack(Stack):

    def __init__(self, scope: Construct, construct_id: str, **kwargs) -> None:
        super().__init__(scope, construct_id, **kwargs)

        self.admin_email_param = CfnParameter(
            self,
            "AdminEmail",
            default="",
            description="Optional: The email address to use for the Consul administrator account. If not specified, 'admin@{DnsHostname}' wil be used."
        )

        self.delayed_job_count_param = CfnParameter(
            self,
            "DelayedJobCount",
            default=2,
            type="Number",
            min_value=1,
            max_value=10,
            description="Required: The number of Delayed Jobs processes to start to process queue events."
        )

        self.admin_email_condition = CfnCondition(
            self,
            "AdminEmailCondition",
            expression=Fn.condition_not(Fn.condition_equals(self.admin_email_param.value, ""))
        )

        # vpc
        vpc = Vpc(
            self,
            "Vpc"
        )

        dns = Dns(self, "Dns")

        bucket = AssetsBucket(
            self,
            "AssetsBucket"
        )

        ses = Ses(
            self,
            "Ses",
            hosted_zone_name=dns.route_53_hosted_zone_name_param.value_as_string,
            additional_iam_user_policies=[bucket.user_policy]
        )

        db_secret = DbSecret(
            self,
            "DbSecret"
        )

        db = AuroraPostgresql(
            self,
            "Db",
            database_name="consul_production",
            db_secret=db_secret,
            vpc=vpc
        )

        with open("consuldemocracy/user_data.sh") as f:
            user_data = f.read()
        asg = Asg(
            self,
            "Asg",
            allow_update_secret = True,
            ami_id=AMI_ID,
            ami_id_param_name_suffix=NEXT_RELEASE_PREFIX,
            secret_arns=[db_secret.secret_arn(), ses.secret_arn()],
            default_instance_type = "t3.xlarge",
            use_graviton = False,
            user_data_contents = user_data,
            user_data_variables={
                "AssetsBucketName": bucket.bucket_name(),
                "DelayedJobCount": self.delayed_job_count_param.value_as_string,
                "DbSecretArn": db_secret.secret_arn(),
                "Hostname": dns.hostname(),
                "HostedZoneName": dns.route_53_hosted_zone_name_param.value_as_string,
                "InstanceSecretName": Aws.STACK_NAME + "/instance/credentials"
            },
            vpc = vpc
        )
        asg.asg.node.add_dependency(db.db_primary_instance)
        Util.add_sg_ingress(db, asg.sg)


        alb = Alb(
            self,
            "Alb",
            asg=asg,
            health_check_path = "/elb-check",
            vpc=vpc
        )
        asg.asg.target_group_arns = [ alb.target_group.ref ]

        dns.add_alb(alb)
        CfnOutput(
            self,
            "FirstUseInstructions",
            description="Instructions for getting started",
            value=f"Click on the DnsSiteUrlOutput link and log in with username of the value of AdminEmailOutput and password of the value of 'admin_password' in the {Aws.STACK_NAME}/instance/credentials secret in Secrets Manager."
        )

        CfnOutput(
            self,
            "AdminEmailOutput",
            description="Email for initial admin user",
            value=Token.as_string(
                Fn.condition_if(
                    self.admin_email_condition.logical_id,
                    self.admin_email_param.value_as_string,
                    f"admin@{dns.route_53_hosted_zone_name_param.value_as_string}"
                )
            )
        )

        parameter_groups = [
            {
                "Label": {
                    "default": "Application Config"
                },
                "Parameters": [
                    self.admin_email_param.logical_id,
                    self.delayed_job_count_param.logical_id
                ]
            }
        ]
        parameter_groups += alb.metadata_parameter_group()
        parameter_groups += bucket.metadata_parameter_group()
        parameter_groups += db_secret.metadata_parameter_group()
        parameter_groups += db.metadata_parameter_group()
        parameter_groups += dns.metadata_parameter_group()
        parameter_groups += asg.metadata_parameter_group()
        parameter_groups += ses.metadata_parameter_group()
        parameter_groups += vpc.metadata_parameter_group()

        # AWS::CloudFormation::Interface
        self.template_options.metadata = {
            "OE::Patterns::TemplateVersion": template_version,
            "AWS::CloudFormation::Interface": {
                "ParameterGroups": parameter_groups,
                "ParameterLabels": {
                    self.admin_email_param.logical_id: {
                        "default": "Consul Admin Email"
                    },
                    self.delayed_job_count_param.logical_id: {
                        "default": "Delayed Job Count"
                    },
                    **alb.metadata_parameter_labels(),
                    **bucket.metadata_parameter_labels(),
                    **db_secret.metadata_parameter_labels(),
                    **db.metadata_parameter_labels(),
                    **dns.metadata_parameter_labels(),
                    **asg.metadata_parameter_labels(),
                    **ses.metadata_parameter_labels(),
                    **vpc.metadata_parameter_labels()
                }
            }
        }
